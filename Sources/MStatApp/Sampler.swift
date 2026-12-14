import Combine
import Foundation
import MStatCore
import MStatLayout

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
    // nil = not collected this tick (nothing on screen needs it): keep the previous value.
    var sensors: SensorsSnapshot?
    var gpu: Double?
    var network: NetworkSnapshot?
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
    private var processes: ProcessMonitor!
    // Created on first use: SMC key discovery (~0.4 s) and CoreWLAN only run if something displays them.
    private lazy var sensors = SensorsMonitor()
    private lazy var gpu = GPUMonitor()
    private lazy var network = NetworkMonitor()
    private var processesWereSampled = false

    init() {
        queue.async { [self] in
            cpu = CPUMonitor()
            memory = MemoryMonitor()
            disk = DiskMonitor()
            processes = ProcessMonitor()
        }
    }

    /// Re-read Wi-Fi name and addresses at the next sample (after a permission change).
    func refreshNetworkDetails() {
        queue.async { [self] in network.invalidateDetails() }
    }

    /// Runs only the collectors `needs` asks for.
    func sample(needs: SamplingNeeds, completion: @escaping @Sendable (Sample) -> Void) {
        queue.async { [self] in
            var s = Sample(cpu: cpu.sample(), memory: memory.sample(), disk: disk.sample(includeIO: needs.diskIO),
                           sensors: needs.sensors ? sensors.sample(detailed: needs.sensorsDetailed,
                                                                   idleInterval: needs.sensorsFresh ? 0 : 6,
                                                                   extraKeys: needs.extraSensorKeys) : nil,
                           gpu: needs.gpu ? gpu.sample() : nil,
                           network: needs.network ? network.sample() : nil)
            if needs.processes {
                // Helpers and XPC services merged into their application.
                let list = ProcessAggregator.byOwner(processes.sample())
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
    private(set) var pressureHistory = History()
    private(set) var readHistory = History()
    private(set) var writeHistory = History()
    private(set) var cpuTempHistory = History()
    private(set) var fanHistory = History()

    /// Fires once per tick, after all values are updated (menu bar redraw).
    let didUpdate = PassthroughSubject<Void, Never>()

    func temperatureValue(_ m: Metric) -> Double? {
        switch m {
        case .cpuTemp: sensors.cpuAverage
        case .gpuTemp: sensors.gpuAverage
        default: nil
        }
    }

    /// Current user layout and open panel: they decide which collectors run (see SamplingNeeds).
    var layout = MenuLayout.standard
    var openPanel: MetricKind?
    /// Module whose panel is previewed in the settings window (collected like an open panel).
    var previewPanel: MetricKind?
    /// Set by the fan controller while rules are active: fresh temperatures every tick.
    var fanControlKeys: Set<String>?
    var needs: SamplingNeeds {
        var n = SamplingNeeds.compute(layout: layout, openPanel: openPanel ?? previewPanel)
        if let keys = fanControlKeys {
            n.sensors = true
            n.sensorsFresh = true
            n.extraSensorKeys = keys
        }
        return n
    }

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
        engine.sample(needs: needs) { [weak self] s in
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
        if let sensors = s.sensors {
            self.sensors = sensors
            if let t = sensors.cpuAverage { cpuTempHistory.append(t) }
            if let f = sensors.fans.first { fanHistory.append(f.rpm) }
        }
        if let gpu = s.gpu {
            self.gpu = gpu
            gpuHistory.append(gpu)
        }
        if let network = s.network {
            self.network = network
            uploadHistory.append(network.uploadBytesPerSec)
            downloadHistory.append(network.downloadBytesPerSec)
        }
        if let p = s.topCPU { topCPU = p }
        if let p = s.topMemory { topMemory = p }
        if let p = s.topDisk { topDisk = p }
        cpuHistory.append(s.cpu.total)
        cpuUserHistory.append(s.cpu.user)
        cpuSystemHistory.append(s.cpu.system)
        memoryHistory.append(s.memory.usedFraction)
        pressureHistory.append(s.memory.pressure)
        readHistory.append(s.disk.readBytesPerSec)
        writeHistory.append(s.disk.writeBytesPerSec)
    }
}
