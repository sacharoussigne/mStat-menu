import Darwin
import Foundation

public struct CPUSnapshot: Sendable {
    public init() {}
    public var total: Double = 0        // 0...1
    public var user: Double = 0
    public var system: Double = 0
    public var perCore: [Double] = []   // 0...1, OS core order
    public var performanceCores = 0
    public var efficiencyCores = 0
    public var loadAverage: (Double, Double, Double) = (0, 0, 0)

    /// Apple Silicon numbers efficiency cores first, then performance cores.
    public var efficiencyUsage: Double { CPUMath.mean(perCore.prefix(efficiencyCores)) }
    public var performanceUsage: Double { CPUMath.mean(perCore.dropFirst(efficiencyCores)) }
    public func isEfficiencyCore(_ index: Int) -> Bool { index < efficiencyCores }
}

/// Raw tick counters for one core: user, system, idle, nice.
public struct CoreTicks: Equatable, Sendable {
    public var user: UInt64, system: UInt64, idle: UInt64, nice: UInt64
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
}

public enum CPUMath {
    public static func mean<C: Collection>(_ values: C) -> Double where C.Element == Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    /// Usage between two samples: (user, system, total) as fractions of elapsed ticks.
    public static func usage(from a: CoreTicks, to b: CoreTicks) -> (user: Double, system: Double, total: Double) {
        let user = Double(b.user &- a.user) + Double(b.nice &- a.nice)
        let system = Double(b.system &- a.system)
        let idle = Double(b.idle &- a.idle)
        let all = user + system + idle
        guard all > 0 else { return (0, 0, 0) }
        return (user / all, system / all, (user + system) / all)
    }
}

public final class CPUMonitor {
    private var previous: [CoreTicks] = []
    private let pCores = sysctlInt("hw.perflevel0.logicalcpu")
    private let eCores = sysctlInt("hw.perflevel1.logicalcpu")

    public init() { previous = Self.readTicks() }

    static func readTicks() -> [CoreTicks] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { i in
            let base = i * Int(CPU_STATE_MAX)
            func t(_ s: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(s)])) }
            return CoreTicks(user: t(CPU_STATE_USER), system: t(CPU_STATE_SYSTEM),
                             idle: t(CPU_STATE_IDLE), nice: t(CPU_STATE_NICE))
        }
    }

    public func sample() -> CPUSnapshot {
        let now = Self.readTicks()
        defer { previous = now }
        var snap = CPUSnapshot()
        snap.performanceCores = pCores
        snap.efficiencyCores = eCores
        guard now.count == previous.count, !now.isEmpty else { return snap }
        var u = 0.0, s = 0.0
        for (a, b) in zip(previous, now) {
            let r = CPUMath.usage(from: a, to: b)
            snap.perCore.append(r.total)
            u += r.user; s += r.system
        }
        let n = Double(now.count)
        snap.user = u / n
        snap.system = s / n
        snap.total = snap.user + snap.system
        var loads = [Double](repeating: 0, count: 3)
        getloadavg(&loads, 3)
        snap.loadAverage = (loads[0], loads[1], loads[2])
        return snap
    }
}

func sysctlInt(_ name: String) -> Int {
    var value: Int64 = 0
    var size = MemoryLayout<Int64>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return 0 }
    return size == 4 ? Int(Int32(truncatingIfNeeded: value)) : Int(value)
}
