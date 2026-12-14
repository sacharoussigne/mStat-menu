import Combine
import Foundation
import MStatCore

struct History {
    let capacity: Int
    private(set) var values: [Double] = []

    init(capacity: Int = 90) { self.capacity = capacity }

    mutating func append(_ v: Double) {
        values.append(v)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}

struct Sample {
    var cpu: CPUSnapshot
    var memory: MemorySnapshot
    var disk: DiskSnapshot
    var sensors: SensorsSnapshot
    var gpu: Double?
    var network: NetworkSnapshot
    var topCPU: [ProcessUsage]?
    var topMemory: [ProcessUsage]?
    var topDisk: [ProcessUsage]?
}

/// Owns the monitors. All calls run on its private serial queue.
final class SamplingEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mstat.sampling", qos: .utility)
    private var cpu: CPUMonitor!
    private var memory: MemoryMonitor!
    private var disk: DiskMonitor!
    private var sensors: SensorsMonitor!
    private var processes: ProcessMonitor!
    private var gpu: GPUMonitor!
    private var network: NetworkMonitor!
    private var processesWereSampled = false

    init() {
        queue.async { [self] in
            cpu = CPUMonitor()
            memory = MemoryMonitor()
            disk = DiskMonitor()
            sensors = SensorsMonitor()   // ~0.4 s SMC key discovery, kept off the main thread
            processes = ProcessMonitor()
            gpu = GPUMonitor()
            network = NetworkMonitor()
        }
    }

    /// Re-read Wi-Fi name and addresses at the next sample (after a permission change).
    func refreshNetworkDetails() {
        queue.async { [self] in network.invalidateDetails() }
    }

    func sample(includeProcesses: Bool, completion: @escaping @Sendable (Sample) -> Void) {
        queue.async { [self] in
            var s = Sample(cpu: cpu.sample(), memory: memory.sample(), disk: disk.sample(),
                           sensors: sensors.sample(detailed: includeProcesses), gpu: gpu.sample(),
                           network: network.sample())
            if includeProcesses {
                let list = processes.sample()
                if processesWereSampled {
                    s.topCPU = Array(list.sorted { $0.cpu > $1.cpu }.prefix(6))
                    s.topDisk = Array(list.filter { $0.diskRead + $0.diskWrite > 0 }
                        .sorted { $0.diskRead + $0.diskWrite > $1.diskRead + $1.diskWrite }.prefix(5))
                }
                s.topMemory = Array(list.sorted { $0.memory > $1.memory }.prefix(6))
                processesWereSampled = true
            } else if processesWereSampled {
                processes.reset()
                processesWereSampled = false
            }
            completion(s)
        }
    }
}

@MainActor
final class Sampler: ObservableObject {
    private(set) var cpu = CPUSnapshot()
    private(set) var memory = MemorySnapshot()
    private(set) var disk = DiskSnapshot()
    private(set) var sensors = SensorsSnapshot()
    private(set) var topCPU: [ProcessUsage] = []
    private(set) var topMemory: [ProcessUsage] = []
    private(set) var topDisk: [ProcessUsage] = []
    private(set) var gpu: Double?
    private(set) var network = NetworkSnapshot()
    private(set) var uploadHistory = History()
    private(set) var downloadHistory = History()

    private(set) var cpuHistory = History()
    private(set) var cpuUserHistory = History()
    private(set) var cpuSystemHistory = History()
    private(set) var gpuHistory = History()
    private(set) var memoryHistory = History()
    private(set) var readHistory = History()
    private(set) var writeHistory = History()
    private(set) var cpuTempHistory = History()
    private(set) var fanHistory = History()

    /// Fires once per tick, after all values are updated (menu bar redraw).
    let didUpdate = PassthroughSubject<Void, Never>()

    /// Number of open detail panels. Process sampling runs only when > 0.
    var detailsVisible = 0

    private let engine = SamplingEngine()
    private var timer: Timer?

    init() {
        restart()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartIfIntervalChanged() }
        }
    }

    private var currentInterval: TimeInterval = 0

    private func restartIfIntervalChanged() {
        if Settings.refreshInterval != currentInterval { restart() }
    }

    func restart() {
        timer?.invalidate()
        currentInterval = Settings.refreshInterval
        let t = Timer(timeInterval: currentInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = currentInterval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    func refreshNetworkDetails() {
        engine.refreshNetworkDetails()
        tick()
    }

    func tick() {
        engine.sample(includeProcesses: detailsVisible > 0) { [weak self] s in
            DispatchQueue.main.async { self?.apply(s) }
        }
    }

    private func apply(_ s: Sample) {
        // One change notification per tick for SwiftUI, instead of one per property.
        objectWillChange.send()
        defer { didUpdate.send() }
        cpu = s.cpu
        memory = s.memory
        disk = s.disk
        sensors = s.sensors
        gpu = s.gpu
        network = s.network
        uploadHistory.append(s.network.uploadBytesPerSec)
        downloadHistory.append(s.network.downloadBytesPerSec)
        if let p = s.topCPU { topCPU = p }
        if let p = s.topMemory { topMemory = p }
        if let p = s.topDisk { topDisk = p }
        cpuHistory.append(s.cpu.total)
        cpuUserHistory.append(s.cpu.user)
        cpuSystemHistory.append(s.cpu.system)
        gpuHistory.append(s.gpu ?? 0)
        memoryHistory.append(s.memory.usedFraction)
        readHistory.append(s.disk.readBytesPerSec)
        writeHistory.append(s.disk.writeBytesPerSec)
        if let t = s.sensors.cpuAverage { cpuTempHistory.append(t) }
        if let f = s.sensors.fans.first { fanHistory.append(f.rpm) }
    }
}
