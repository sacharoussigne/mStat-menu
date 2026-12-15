import CPrivate
import Foundation

public enum SensorGroup: String, CaseIterable, Sendable {
    case cpuPerformance = "CPU cœurs performance"
    case cpuEfficiency = "CPU cœurs efficacité"
    case gpu = "GPU"
    case ssd = "SSD"
    case battery = "Batterie"
    case wireless = "Wi-Fi"
    case airflow = "Air ambiant"
    case other = "Autres"

    /// Stable identifier stored in fan rules ("cpuPerformance", "gpu", …).
    public var id: String { String(describing: self) }

    public static func from(id: String) -> SensorGroup? { allCases.first { $0.id == id } }

    /// Grouping of SMC temperature keys, based on M-series key prefixes.
    public static func forSMCKey(_ key: String) -> SensorGroup {
        if key.hasPrefix("Tp") { return .cpuPerformance }
        if key.hasPrefix("Te") { return .cpuEfficiency }
        if key.hasPrefix("Tg") { return .gpu }
        if key.hasPrefix("TH") { return .ssd }
        if key.hasPrefix("TB") { return .battery }
        if key.hasPrefix("TW") { return .wireless }
        if key.hasPrefix("TA") || key.hasPrefix("Ta") { return .airflow }
        return .other
    }
}

public struct TemperatureSensor: Sendable, Identifiable {
    public var id: String { key }
    public var key: String
    public var group: SensorGroup
    public var celsius: Double
}

public struct FanInfo: Sendable, Identifiable {
    public var id: Int
    public var rpm: Double
    public var minRPM: Double
    public var maxRPM: Double
    public var targetRPM: Double
    public var manualMode: Bool
    public var fraction: Double { maxRPM > minRPM ? max(0, min(1, (rpm - minRPM) / (maxRPM - minRPM))) : 0 }
}

public struct SensorsSnapshot: Sendable {
    public init() {}
    public var temperatures: [TemperatureSensor] = []
    public var fans: [FanInfo] = []

    public func average(_ groups: Set<SensorGroup>) -> Double? {
        let v = temperatures.filter { groups.contains($0.group) }.map(\.celsius)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    public func maximum(_ groups: Set<SensorGroup>) -> Double? {
        temperatures.filter { groups.contains($0.group) }.map(\.celsius).max()
    }

    public var cpuAverage: Double? { average([.cpuPerformance, .cpuEfficiency]) }
    public var cpuMax: Double? { maximum([.cpuPerformance, .cpuEfficiency]) }
    public var gpuAverage: Double? { average([.gpu]) }
}

public final class SensorsMonitor {
    private let smc: SMC?
    private var tempKeys: [String] = []

    public init(smc: SMC? = SMC()) {
        self.smc = smc
        discoverKeys()
    }

    /// Enumerate SMC keys once, keep float temperature keys with plausible values.
    private func discoverKeys() {
        guard let smc else { return }
        tempKeys = smc.allKeys().filter { key in
            guard key.hasPrefix("T"), let v = smc.read(key), v.type == "flt ",
                  let c = v.doubleValue else { return false }
            return Self.plausible(c)
        }
    }

    static func plausible(_ c: Double) -> Bool { c > 5 && c < 130 }

    private var lastTemperatures: [TemperatureSensor] = []
    private var lastTemperatureRead = Date.distantPast

    /// - Parameter detailed: a panel is open. Then every sensor is read on each call.
    ///   Otherwise only the summary groups (not `.other`) are read, at most every `idleInterval` seconds:
    ///   temperatures move slowly and SMC reads are the most expensive part of a tick.
    ///   `extraKeys` are read even in summary mode (fan rules on a specific sensor).
    public func sample(detailed: Bool = true, idleInterval: TimeInterval = 6, extraKeys: Set<String> = []) -> SensorsSnapshot {
        guard let smc else { return SensorsSnapshot() }
        var snap = SensorsSnapshot()
        let now = Date()
        if detailed || now.timeIntervalSince(lastTemperatureRead) >= idleInterval || lastTemperatures.isEmpty {
            let keys = detailed ? tempKeys
                : tempKeys.filter { SensorGroup.forSMCKey($0) != .other || extraKeys.contains($0) }
            lastTemperatures = keys.compactMap { key in
                guard let c = smc.readDouble(key), Self.plausible(c) else { return nil }
                return TemperatureSensor(key: key, group: .forSMCKey(key), celsius: c)
            }
            lastTemperatureRead = now
        }
        snap.temperatures = lastTemperatures
        let fanCount = Int(smc.readDouble("FNum") ?? 0)
        snap.fans = (0..<fanCount).map { i in
            FanInfo(id: i,
                    rpm: smc.readDouble("F\(i)Ac") ?? 0,
                    minRPM: smc.readDouble("F\(i)Mn") ?? 0,
                    maxRPM: smc.readDouble("F\(i)Mx") ?? 0,
                    targetRPM: smc.readDouble("F\(i)Tg") ?? 0,
                    manualMode: (smc.readDouble("F\(i)Md") ?? 0) == 1)
        }
        return snap
    }

    /// Die sensors from the IOHID event system (e.g. "PMU tdie1"). Debug/cross-check only.
    public static func hidTemperatures() -> [(name: String, celsius: Double)] {
        guard let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else { return [] }
        let match = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        IOHIDEventSystemClientSetMatching(client, match)
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [AnyObject] else { return [] }
        return services.compactMap { obj in
            let service = unsafeBitCast(obj, to: IOHIDServiceClientRef.self)
            guard let name = IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String,
                  let event = IOHIDServiceClientCopyEvent(service, Int64(kIOHIDEventTypeTemperature), 0, 0)
            else { return nil }
            let c = IOHIDEventGetFloatValue(event, Int32(kIOHIDEventTypeTemperature << 16))
            return plausible(c) ? (name, c) : nil
        }.sorted { $0.name < $1.name }
    }
}
