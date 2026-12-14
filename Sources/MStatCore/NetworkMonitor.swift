import CoreWLAN
import Darwin
import Foundation
import SystemConfiguration

public enum InterfaceKind: String, Sendable {
    case wifi = "Wi-Fi"
    case ethernet = "Ethernet"
    case other = "Autre"
}

public struct NetworkInterfaceInfo: Sendable {
    public init(name: String, kind: InterfaceKind) { self.name = name; self.kind = kind }
    public var name: String            // BSD name, e.g. en0
    public var kind: InterfaceKind
    public var ssid: String?           // nil without location permission
    public var rssi: Int?              // dBm
    public var noise: Int?             // dBm
    public var linkRate: Double?       // Mb/s
}

public struct NetworkSnapshot: Sendable {
    public init() {}
    public var uploadBytesPerSec: Double = 0
    public var downloadBytesPerSec: Double = 0
    public var totalSent: UInt64 = 0
    public var totalReceived: UInt64 = 0
    public var interface: NetworkInterfaceInfo?
    public var ipv4: String?
    public var ipv6: String?
    public var router: String?
}

public enum NetworkMath {
    private static let excludedPrefixes = ["lo", "utun", "awdl", "llw", "bridge", "ap", "anpi", "gif", "stf"]

    /// Physical interfaces only: tunnels (VPN) and virtual links would count the same traffic twice.
    public static func isCounted(_ name: String) -> Bool {
        name.hasPrefix("en") && !excludedPrefixes.contains { name.hasPrefix($0) }
    }

    /// Plain-language Wi-Fi signal quality from RSSI.
    public static func signalQuality(rssi: Int) -> String {
        switch rssi {
        case (-55)...: "Excellent"
        case (-67)...: "Bon"
        case (-75)...: "Moyen"
        default: "Faible"
        }
    }
}

public final class NetworkMonitor {
    private var lastCounters: (rx: UInt64, tx: UInt64)?
    private var lastTime: Date?
    private var cachedDetails: (interface: NetworkInterfaceInfo?, ipv4: String?, ipv6: String?, router: String?)
    private var lastDetailsRefresh = Date.distantPast
    private let store = SCDynamicStoreCreate(nil, "mstat" as CFString, nil, nil)

    public init() {}

    /// Force the interface details to refresh at the next sample (e.g. after location permission changes).
    public func invalidateDetails() { lastDetailsRefresh = .distantPast }

    public func sample() -> NetworkSnapshot {
        var snap = NetworkSnapshot()
        let now = Date()
        let counters = Self.readCounters()
        snap.totalReceived = counters.rx
        snap.totalSent = counters.tx
        if let last = lastCounters, let t = lastTime {
            let dt = now.timeIntervalSince(t)
            snap.downloadBytesPerSec = RateMath.rate(from: last.rx, to: counters.rx, seconds: dt)
            snap.uploadBytesPerSec = RateMath.rate(from: last.tx, to: counters.tx, seconds: dt)
        }
        lastCounters = counters
        lastTime = now

        // Addresses and Wi-Fi details change rarely; CoreWLAN calls are not free: refresh every 30 s.
        if now.timeIntervalSince(lastDetailsRefresh) > 30 {
            cachedDetails = readDetails()
            lastDetailsRefresh = now
        }
        snap.interface = cachedDetails.interface
        snap.ipv4 = cachedDetails.ipv4
        snap.ipv6 = cachedDetails.ipv6
        snap.router = cachedDetails.router
        return snap
    }

    /// 64-bit byte counters per interface from `net.link.generic.ifdata` (struct ifmibdata).
    /// NET_RT_IFLIST2 and getifaddrs return values truncated to 32 bits on recent macOS.
    static func readCounters() -> (rx: UInt64, tx: UInt64) {
        guard let list = if_nameindex() else { return (0, 0) }
        defer { if_freenameindex(list) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var i = 0
        while list[i].if_index != 0, let cName = list[i].if_name {
            defer { i += 1 }
            guard NetworkMath.isCounted(String(cString: cName)) else { continue }
            var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA,
                                Int32(list[i].if_index), IFDATA_GENERAL]
            var data = ifmibdata()
            var size = MemoryLayout<ifmibdata>.size
            guard sysctl(&mib, 6, &data, &size, nil, 0) == 0 else { continue }
            rx += data.ifmd_data.ifi_ibytes
            tx += data.ifmd_data.ifi_obytes
        }
        return (rx, tx)
    }

    private func readDetails() -> (NetworkInterfaceInfo?, String?, String?, String?) {
        var primary: String?
        var router: String?
        if let store, let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString)
            as? [String: Any] {
            primary = global["PrimaryInterface"] as? String
            router = global["Router"] as? String
        }
        guard let name = primary else { return (nil, nil, nil, nil) }

        var info = NetworkInterfaceInfo(name: name, kind: name.hasPrefix("en") ? .ethernet : .other)
        if let wifi = CWWiFiClient.shared().interface(), wifi.interfaceName == name {
            info.kind = .wifi
            info.ssid = wifi.ssid()
            let rssi = wifi.rssiValue()
            info.rssi = rssi != 0 ? rssi : nil
            let noise = wifi.noiseMeasurement()
            info.noise = noise != 0 ? noise : nil
            let rate = wifi.transmitRate()
            info.linkRate = rate > 0 ? rate : nil
        }
        let (v4, v6) = Self.addresses(of: name)
        return (info, v4, v6, router)
    }

    /// First IPv4 and first global IPv6 (link-local fe80:: skipped) of an interface.
    static func addresses(of name: String) -> (String?, String?) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return (nil, nil) }
        defer { freeifaddrs(list) }
        var v4: String?, v6: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard String(cString: ifa.ifa_name) == name, let addr = ifa.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            if family == AF_INET, v4 == nil { v4 = text }
            if family == AF_INET6, v6 == nil, !text.lowercased().hasPrefix("fe80") { v6 = text }
        }
        return (v4, v6)
    }
}
