import Foundation
import MStatCore

/// `mstat-dump bench`: cost of the expensive calls.
func runBench() {
    guard let smc = SMC() else { return }
    let keys = ["Tp00", "Tp01", "Te04", "Tg0C", "TB0T", "F0Ac"]
    _ = keys.map { smc.read($0) }   // fill key info cache
    func measure(_ label: String, _ n: Int, _ body: () -> Void) {
        let wall = Date()
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        let cpu0 = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        for _ in 0..<n { body() }
        getrusage(RUSAGE_SELF, &usage)
        let cpu1 = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        print(String(format: "%@: wall %.3f ms, cpu %.3f ms per call", label,
                     Date().timeIntervalSince(wall) * 1000 / Double(n), (cpu1 - cpu0) * 1000 / Double(n)))
    }
    measure("SMC read (cached info)", 300) { _ = smc.read("Tp01") }
    let sensors = SensorsMonitor(smc: smc)
    measure("sensors full", 10) { _ = sensors.sample(detailed: true) }
    measure("volumes", 5) { _ = DiskMonitor().sample() }
    let cpu = CPUMonitor(); measure("cpu", 50) { _ = cpu.sample() }
    let mem = MemoryMonitor(); measure("memory", 50) { _ = mem.sample() }
    let gpu = GPUMonitor(); measure("gpu", 50) { _ = gpu.sample() }
    let net = NetworkMonitor(); _ = net.sample(); measure("network", 50) { _ = net.sample() }
}
