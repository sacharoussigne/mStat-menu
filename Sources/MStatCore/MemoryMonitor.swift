import Darwin
import Foundation

public struct MemorySnapshot: Sendable {
    public init() {}
    public var total: UInt64 = 0
    public var app: UInt64 = 0
    public var wired: UInt64 = 0
    public var compressed: UInt64 = 0
    public var cached: UInt64 = 0
    public var free: UInt64 = 0
    public var swapUsed: UInt64 = 0
    public var swapTotal: UInt64 = 0
    public var pressureLevel = 1   // 1 normal, 2 warning, 4 critical
    /// Memory pressure 0...1, same scale as Activity Monitor (1 - kern.memorystatus_level / 100).
    public var pressure: Double = 0

    /// Same definition as Activity Monitor: app + wired + compressed.
    public var used: UInt64 { app + wired + compressed }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

public struct VMPageCounts: Sendable {
    public var free, active, inactive, speculative, wired, compressor, internalPages, external, purgeable: UInt64
    public init(free: UInt64, active: UInt64, inactive: UInt64, speculative: UInt64, wired: UInt64,
                compressor: UInt64, internalPages: UInt64, external: UInt64, purgeable: UInt64) {
        self.free = free; self.active = active; self.inactive = inactive; self.speculative = speculative
        self.wired = wired; self.compressor = compressor; self.internalPages = internalPages
        self.external = external; self.purgeable = purgeable
    }
}

public enum MemoryMath {
    /// `kern.memorystatus_level` is the percentage of memory still available.
    public static func pressure(fromAvailableLevel level: Int) -> Double {
        Double(100 - min(100, max(0, level))) / 100
    }

    public static func snapshot(pages p: VMPageCounts, pageSize: UInt64, total: UInt64) -> MemorySnapshot {
        var m = MemorySnapshot()
        m.total = total
        m.app = (p.internalPages > p.purgeable ? p.internalPages - p.purgeable : 0) * pageSize
        m.wired = p.wired * pageSize
        m.compressed = p.compressor * pageSize
        m.cached = (p.external + p.purgeable) * pageSize
        // Cached files are listed on their own: they are not part of "free".
        m.free = total > m.used + m.cached ? total - m.used - m.cached : 0
        return m
    }
}

public final class MemoryMonitor {
    private let total = UInt64(sysctlInt("hw.memsize"))
    public init() {}

    public func sample() -> MemorySnapshot {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { var empty = MemorySnapshot(); empty.total = total; return empty }
        let pages = VMPageCounts(
            free: UInt64(stats.free_count), active: UInt64(stats.active_count),
            inactive: UInt64(stats.inactive_count), speculative: UInt64(stats.speculative_count),
            wired: UInt64(stats.wire_count), compressor: UInt64(stats.compressor_page_count),
            internalPages: UInt64(stats.internal_page_count), external: UInt64(stats.external_page_count),
            purgeable: UInt64(stats.purgeable_count))
        var m = MemoryMath.snapshot(pages: pages, pageSize: UInt64(vm_kernel_page_size), total: total)

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            m.swapUsed = swap.xsu_used
            m.swapTotal = swap.xsu_total
        }
        m.pressureLevel = max(1, sysctlInt("kern.memorystatus_vm_pressure_level"))
        m.pressure = MemoryMath.pressure(fromAvailableLevel: sysctlInt("kern.memorystatus_level"))
        return m
    }
}
