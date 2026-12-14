import Foundation
import MStatCore

// Debug tool: print every metric once, to compare with Activity Monitor / powermetrics.
if CommandLine.arguments.dropFirst().first == "bench" { runBench(); exit(0) }
let cpu = CPUMonitor()
let processes = ProcessMonitor()
_ = processes.sample()
let disk = DiskMonitor()
_ = disk.sample()
let sensorsStart = Date()
let sensors = SensorsMonitor()
print(String(format: "SMC key discovery: %.2f s", Date().timeIntervalSince(sensorsStart)))
Thread.sleep(forTimeInterval: 1)

let c = cpu.sample()
print(String(format: "\nCPU total %.1f%% (user %.1f%%, system %.1f%%) load %.2f %.2f %.2f",
             c.total * 100, c.user * 100, c.system * 100, c.loadAverage.0, c.loadAverage.1, c.loadAverage.2))
print("Cores (\(c.performanceCores)P + \(c.efficiencyCores)E):",
      c.perCore.map { String(format: "%.0f", $0 * 100) }.joined(separator: " "))
print(String(format: "Clusters: E %.0f%%, P %.0f%%", c.efficiencyUsage * 100, c.performanceUsage * 100))
print("GPU:", GPUMonitor().sample().map { String(format: "%.0f%%", $0 * 100) } ?? "n/a")

let m = MemoryMonitor().sample()
let gb = { (b: UInt64) in String(format: "%.2f GB", Double(b) / 1_073_741_824) }
print("\nRAM used \(gb(m.used)) / \(gb(m.total)) (app \(gb(m.app)), wired \(gb(m.wired)), compressed \(gb(m.compressed)), cached \(gb(m.cached)))")
print("Swap \(gb(m.swapUsed)) / \(gb(m.swapTotal)), pressure level \(m.pressureLevel), pressure \(Int(m.pressure * 100))%")

let d = disk.sample()
print("\nDisk read \(String(format: "%.1f", d.readBytesPerSec / 1e6)) MB/s, write \(String(format: "%.1f", d.writeBytesPerSec / 1e6)) MB/s")
for v in d.volumes { print("  \(v.name) (\(v.path)): \(gb(v.used)) / \(gb(v.total))") }

let s = sensors.sample()
print("\nTemperatures (\(s.temperatures.count) SMC sensors):")
for g in SensorGroup.allCases {
    let list = s.temperatures.filter { $0.group == g }
    guard !list.isEmpty else { continue }
    let avg = list.map(\.celsius).reduce(0, +) / Double(list.count)
    print(String(format: "  %@: avg %.1f °C, max %.1f °C (%d)", g.rawValue, avg, list.map(\.celsius).max()!, list.count))
}
for f in s.fans {
    print(String(format: "Fan %d: %.0f RPM (min %.0f, max %.0f, target %.0f, manual %@)",
                 f.id, f.rpm, f.minRPM, f.maxRPM, f.targetRPM, f.manualMode ? "yes" : "no"))
}
print("\nHID sensors:")
for h in SensorsMonitor.hidTemperatures() { print(String(format: "  %@: %.1f °C", h.name, h.celsius)) }

let top = ProcessAggregator.byOwner(processes.sample()).sorted { $0.cpu > $1.cpu }.prefix(8)
print("\nTop CPU (by application):")
for p in top {
    print(String(format: "  %6.1f%%  %@%@", p.cpu * 100, p.name, p.count > 1 ? " ×\(p.count)" : ""),
          p.appPath.map { "  [\($0)]" } ?? "")
}

let network = NetworkMonitor()
_ = network.sample()
Thread.sleep(forTimeInterval: 1)
let n = network.sample()
print("\nNetwork up \(String(format: "%.1f", n.uploadBytesPerSec / 1e3)) KB/s, down \(String(format: "%.1f", n.downloadBytesPerSec / 1e3)) KB/s")
print("Totals since boot: received \(gb(n.totalReceived)), sent \(gb(n.totalSent))")
if let i = n.interface {
    print("Interface \(i.name) \(i.kind.rawValue), ssid \(i.ssid ?? "hidden"), rssi \(i.rssi.map(String.init) ?? "-") dBm, link \(i.linkRate.map { String(format: "%.0f", $0) } ?? "-") Mb/s")
}
print("IPv4 \(n.ipv4 ?? "-"), IPv6 \(n.ipv6 ?? "-"), router \(n.router ?? "-")")
