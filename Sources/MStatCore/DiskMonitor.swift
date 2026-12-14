import Foundation
import IOKit

public struct VolumeInfo: Sendable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var total: UInt64
    public var available: UInt64
    public var used: UInt64 { total > available ? total - available : 0 }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

public struct DiskSnapshot: Sendable {
    public init() {}
    public var volumes: [VolumeInfo] = []
    public var readBytesPerSec: Double = 0
    public var writeBytesPerSec: Double = 0
    /// Startup volume, used for the menu bar item.
    public var main: VolumeInfo? { volumes.first { $0.path == "/" } ?? volumes.first }
}

public final class DiskMonitor {
    private var lastCounters: (read: UInt64, write: UInt64)?
    private var lastTime: Date?
    private var lastVolumes: [VolumeInfo] = []
    private var lastVolumeRefresh = Date.distantPast

    public init() {}

    /// - Parameter includeIO: read the I/O counters. When skipped, the next rate starts fresh.
    public func sample(includeIO: Bool = true) -> DiskSnapshot {
        var snap = DiskSnapshot()
        // Volume capacity changes slowly and the "important usage" value is an IPC to the
        // CacheDelete daemon: refresh every 2 min.
        if Date().timeIntervalSince(lastVolumeRefresh) > 120 {
            lastVolumes = Self.readVolumes()
            lastVolumeRefresh = Date()
        }
        snap.volumes = lastVolumes

        let now = Date()
        guard includeIO else {
            lastCounters = nil
            return snap
        }
        let counters = Self.readIOCounters()
        if let last = lastCounters, let t = lastTime {
            let dt = now.timeIntervalSince(t)
            // Counters drop when a volume is ejected: RateMath reports 0 instead of a wrapped delta.
            snap.readBytesPerSec = RateMath.rate(from: last.read, to: counters.read, seconds: dt)
            snap.writeBytesPerSec = RateMath.rate(from: last.write, to: counters.write, seconds: dt)
        }
        lastCounters = counters
        lastTime = now
        return snap
    }

    static func readVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.volumeIsBrowsable == true,
                  let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let avail = v.volumeAvailableCapacityForImportantUsage ?? 0
            return VolumeInfo(name: v.volumeName ?? url.lastPathComponent, path: url.path,
                              total: UInt64(total), available: UInt64(max(0, avail)))
        }
    }

    /// Cumulative bytes read/written by all block storage drivers.
    static func readIOCounters() -> (read: UInt64, write: UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == kIOReturnSuccess else { return (0, 0) }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString,
                                                              kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (read, write)
    }
}
