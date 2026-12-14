import Foundation

/// Temperature a rule watches: a sensor group (hottest sensor of the group), a global value or one SMC key.
public enum SensorSource: Codable, Hashable, Sendable {
    /// `SensorGroup` id in MStatCore (e.g. "cpuPerformance"), or one of the global ids below.
    case group(String)
    case key(String)

    /// Average of every CPU core sensor: the CPU temperature shown in the menu bar and panels.
    public static let cpuAverage = SensorSource.group("cpu.avg")
    /// Hottest CPU core sensor, performance and efficiency cores together.
    public static let cpuMax = SensorSource.group("cpu.max")
    /// Average of the GPU sensors.
    public static let gpuAverage = SensorSource.group("gpu.avg")
}

public struct FanTier: Codable, Hashable, Sendable {
    public var celsius: Double
    public var rpm: Double
    public init(_ celsius: Double, _ rpm: Double) { self.celsius = celsius; self.rpm = rpm }
}

public struct FanRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    /// nil = every fan.
    public var fan: Int?
    public var source: SensorSource
    public var tiers: [FanTier]
    /// Interpolate between tiers instead of jumping.
    public var smooth: Bool

    public init(id: UUID = UUID(), name: String, enabled: Bool = true, fan: Int? = nil, source: SensorSource,
                tiers: [FanTier], smooth: Bool = false) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.fan = fan
        self.source = source
        self.tiers = tiers
        self.smooth = smooth
    }

    public var sortedTiers: [FanTier] { tiers.sorted { $0.celsius < $1.celsius } }

    public func applies(to fan: Int) -> Bool { self.fan == nil || self.fan == fan }

    /// "Ajouter une règle" presets; `maxRPM` is the fan maximum.
    public static func presets(maxRPM: Double) -> [(name: String, rule: FanRule)] {
        let p = SensorSource.group("cpuPerformance")
        return [
            ("Équilibré", FanRule(name: "Équilibré", source: p,
                                  tiers: [FanTier(65, 3000), FanTier(75, 4500), FanTier(85, maxRPM)], smooth: true)),
            ("Performance", FanRule(name: "Performance", source: p,
                                    tiers: [FanTier(55, 3500), FanTier(65, 5000), FanTier(75, maxRPM)], smooth: true)),
            ("Discret", FanRule(name: "Discret", source: p,
                                tiers: [FanTier(80, 3500), FanTier(90, maxRPM)])),
            ("GPU", FanRule(name: "GPU", source: .group("gpu"),
                            tiers: [FanTier(70, 3500), FanTier(80, maxRPM)], smooth: true)),
        ]
    }
}

public struct FanSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var rules: [FanRule]
    /// Degrees a temperature must drop below a tier before the fan slows down.
    public var hysteresis: Double
    /// Hottest CPU sensor at or above this → fan at maximum, whatever the rules.
    public var emergencyCelsius: Double
    /// nil = true: rules never make a fan slower than macOS would (see `FanArbiter`).
    public var respectMacOSFloor: Bool?

    public var keepsMacOSFloor: Bool { respectMacOSFloor ?? true }

    public init(enabled: Bool = false, rules: [FanRule] = [], hysteresis: Double = 3, emergencyCelsius: Double = 95) {
        self.enabled = enabled
        self.rules = rules
        self.hysteresis = hysteresis
        self.emergencyCelsius = emergencyCelsius
    }

    public static func load(_ data: Data?) -> FanSettings {
        data.flatMap { try? JSONDecoder().decode(FanSettings.self, from: $0) } ?? FanSettings()
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
}

/// Turns temperatures into a demanded rpm per fan. Keeps per-rule state for hysteresis.
public final class FanEvaluator {
    private var stepIndex: [UUID: Int] = [:]
    private var smoothActive: [UUID: Bool] = [:]

    public init() {}

    /// rpm a rule asks for at `celsius`, nil when below its first tier.
    public func demand(_ rule: FanRule, celsius: Double, hysteresis: Double) -> Double? {
        let tiers = rule.sortedTiers
        guard let first = tiers.first, celsius.isFinite else { return nil }
        if rule.smooth {
            var active = smoothActive[rule.id] ?? false
            if celsius >= first.celsius { active = true } else if celsius < first.celsius - hysteresis { active = false }
            smoothActive[rule.id] = active
            guard active else { return nil }
            if celsius <= first.celsius { return first.rpm }
            for (a, b) in zip(tiers, tiers.dropFirst()) where celsius <= b.celsius {
                let t = (celsius - a.celsius) / max(b.celsius - a.celsius, 0.001)
                return a.rpm + (b.rpm - a.rpm) * t
            }
            return tiers.last?.rpm
        }
        let reached = tiers.lastIndex { celsius >= $0.celsius } ?? -1
        var index = stepIndex[rule.id] ?? -1
        if reached > index {
            index = reached
        } else {
            // Step down one tier at a time, only once clearly below it.
            while index > reached, index >= 0, celsius < tiers[index].celsius - hysteresis { index -= 1 }
        }
        stepIndex[rule.id] = index
        return index >= 0 ? tiers[index].rpm : nil
    }

    public struct Decision: Equatable, Sendable {
        /// nil = no rule asks for anything.
        public var rpm: Double?
        public var ruleID: UUID?
        public var emergency: Bool
        public init(rpm: Double?, ruleID: UUID?, emergency: Bool) {
            self.rpm = rpm; self.ruleID = ruleID; self.emergency = emergency
        }
    }

    /// Most demanding enabled rule for `fan`; emergency overrides everything.
    public func decide(fan: Int, settings: FanSettings, temperature: (SensorSource) -> Double?,
                       cpuMax: Double?, fanMax: Double) -> Decision {
        if let hot = cpuMax, hot >= settings.emergencyCelsius {
            return Decision(rpm: fanMax, ruleID: nil, emergency: true)
        }
        var best: (rpm: Double, id: UUID)?
        for rule in settings.rules where rule.enabled && rule.applies(to: fan) {
            guard let c = temperature(rule.source),
                  let rpm = demand(rule, celsius: c, hysteresis: settings.hysteresis) else { continue }
            if best == nil || rpm > best!.rpm { best = (min(rpm, fanMax), rule.id) }
        }
        return Decision(rpm: best?.rpm, ruleID: best?.id, emergency: false)
    }
}

/// "Never below macOS": decides between automatic and manual control for one fan.
/// While automatic, the rpm macOS runs at is the reference; mStat takes over only to go faster,
/// and while it holds the fan never goes under that reference.
public struct FanArbiter: Equatable, Sendable {
    public enum Command: Equatable, Sendable {
        case automatic
        case manual(Double)
    }

    public private(set) var isManual = false
    /// rpm macOS was running at when mStat took over.
    public private(set) var floor: Double = 0
    /// Minimum gain over macOS before taking control, to avoid toggling for nothing.
    public var margin: Double = 150

    public init() {}

    /// - Parameter respectFloor: false = the rule's speed is applied as is, even below macOS.
    public mutating func update(demand: Double?, actualRPM: Double, emergency: Bool,
                                respectFloor: Bool = true) -> Command {
        guard let demand else {
            isManual = false
            return .automatic
        }
        guard respectFloor || emergency else {
            isManual = true
            floor = 0
            return .manual(demand)
        }
        if !isManual {
            guard emergency || demand > actualRPM + margin else { return .automatic }
            isManual = true
            floor = actualRPM
        }
        return .manual(max(demand, floor))
    }

    public mutating func reset() {
        isManual = false
        floor = 0
    }
}
