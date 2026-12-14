import Darwin
import Foundation

public struct ProcessUsage: Sendable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var name: String
    public var cpu: Double        // fraction of one core (1.0 = 100 %)
    public var memory: UInt64     // physical footprint, bytes
    public var diskRead: Double = 0   // bytes per second
    public var diskWrite: Double = 0  // bytes per second
    /// Application the process belongs to (outermost .app), nil for plain processes.
    public var appPath: String?
    /// Processes merged into this entry (see ProcessAggregator).
    public var count = 1

    public init(pid: Int32, name: String, cpu: Double, memory: UInt64, diskRead: Double = 0, diskWrite: Double = 0,
                appPath: String? = nil, count: Int = 1) {
        self.pid = pid
        self.name = name
        self.cpu = cpu
        self.memory = memory
        self.diskRead = diskRead
        self.diskWrite = diskWrite
        self.appPath = appPath
        self.count = count
    }
}

public enum RateMath {
    /// Bytes per second between two cumulative counters; 0 if the counter went back or no time elapsed.
    public static func rate(from previous: UInt64, to current: UInt64, seconds: Double) -> Double {
        guard seconds > 0, current >= previous else { return 0 }
        return Double(current - previous) / seconds
    }
}

/// Per-process CPU and memory, limited to processes readable by the current user.
public final class ProcessMonitor {
    private var lastCPUTime: [Int32: UInt64] = [:]   // nanoseconds
    private var lastDiskIO: [Int32: (read: UInt64, write: UInt64)] = [:]
    private var lastSample: UInt64 = 0
    private let owners = ProcessOwnerResolver()
    private let timebase: mach_timebase_info_data_t = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return tb
    }()

    public init() {}

    public func sample() -> [ProcessUsage] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(count) * 2)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
        guard n > 0 else { return [] }
        let now = mach_absolute_time()
        let elapsedNs = Double(toNanos(now &- lastSample))
        var result: [ProcessUsage] = []
        var times: [Int32: UInt64] = [:]
        var diskIO: [Int32: (read: UInt64, write: UInt64)] = [:]
        let elapsedSec = elapsedNs / 1e9

        for pid in pids.prefix(Int(n)) where pid > 0 {
            var info = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard ok == 0 else { continue }
            let cpuNs = toNanos(info.ri_user_time + info.ri_system_time)
            times[pid] = cpuNs
            var cpu = 0.0
            if lastSample != 0, elapsedNs > 0, let prev = lastCPUTime[pid], cpuNs >= prev {
                cpu = Double(cpuNs - prev) / elapsedNs
            }
            let io = (read: info.ri_diskio_bytesread, write: info.ri_diskio_byteswritten)
            diskIO[pid] = io
            let owner = owners.owner(pid: pid, processName: Self.name(of: pid))
            var usage = ProcessUsage(pid: pid, name: owner.name, cpu: cpu, memory: info.ri_phys_footprint,
                                     appPath: owner.appPath)
            if lastSample != 0, let prev = lastDiskIO[pid] {
                usage.diskRead = RateMath.rate(from: prev.read, to: io.read, seconds: elapsedSec)
                usage.diskWrite = RateMath.rate(from: prev.write, to: io.write, seconds: elapsedSec)
            }
            result.append(usage)
        }
        lastCPUTime = times
        lastDiskIO = diskIO
        owners.prune(keeping: Set(times.keys))
        lastSample = now
        return result
    }

    public func reset() {
        lastCPUTime = [:]
        lastDiskIO = [:]
        lastSample = 0
    }

    private func toNanos(_ t: UInt64) -> UInt64 {
        t &* UInt64(timebase.numer) / UInt64(timebase.denom)
    }

    static func name(of pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        if proc_name(pid, &buf, UInt32(buf.count)) > 0 {
            return String(cString: buf)
        }
        return "pid \(pid)"
    }
}
