import AppKit
import MStatCore
import MStatLayout

/// Runs the noise / temperature calibration: room reference, noise sweep, thermal sweeps under load,
/// cool down. Drives the fans through the helper while the rules are paused.
@MainActor
final class CalibrationRunner: ObservableObject {
    enum Phase: Equatable {
        case room
        case noise(step: Int, of: Int)
        case thermal(CalibrationLoad, step: Int, of: Int)
        case coolDown

        var title: String {
            switch self {
            case .room: "Mesure du bruit de la pièce"
            case let .noise(s, n): "Bruit du ventilateur · vitesse \(s)/\(n)"
            case let .thermal(load, s, n): "\(load == .cpu ? "Charge CPU" : "Charge GPU") · vitesse \(s)/\(n), attente d'une température stable"
            case .coolDown: "Refroidissement"
            }
        }
    }

    enum State: Equatable {
        case idle
        case running(Phase)
        case finished(CalibrationRecord)
        case failed(String)
    }

    struct Durations {
        var roomSettle: TimeInterval, room: TimeInterval
        var noiseSteps: Int, noiseSettle: TimeInterval, noiseMeasure: TimeInterval
        var thermalSteps: Int, thermalWindow: TimeInterval, thermalMax: TimeInterval, thermalEstimate: TimeInterval
        var coolDown: TimeInterval

        static let normal = Durations(roomSettle: 10, room: 80, noiseSteps: 10, noiseSettle: 3, noiseMeasure: 5,
                                      thermalSteps: 5, thermalWindow: 60, thermalMax: 240, thermalEstimate: 180,
                                      coolDown: 60)
        /// `-calibrationQuick YES`: whole flow in a few minutes, for testing.
        static let quick = Durations(roomSettle: 3, room: 10, noiseSteps: 3, noiseSettle: 2, noiseMeasure: 3,
                                     thermalSteps: 2, thermalWindow: 20, thermalMax: 60, thermalEstimate: 45,
                                     coolDown: 10)
    }

    private struct Abort: LocalizedError {
        var errorDescription: String?
    }

    /// Hottest CPU sensor that stops lowering the fan during the thermal sweep (emergency is 95 °C).
    static let thermalLimit = 92.0

    @Published private(set) var state: State = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var liveNoise: Double?
    @Published private(set) var liveRPM: Double = 0
    @Published private(set) var liveTemp: Double?
    @Published private(set) var tempTrace: [Double] = []
    @Published private(set) var noiseTrace: [Double] = []

    private let sampler: Sampler
    private let fans: FanController
    private let store: CalibrationStore
    private let meter = AudioLevelMeter()
    private let load = LoadGenerator()
    private var task: Task<Void, Never>?
    private var sleepObserver: NSObjectProtocol?
    private var wentToSleep = false
    private var durations = UserDefaults.standard.bool(forKey: "calibrationQuick") ? Durations.quick : .normal
    private var started = Date()
    private var estimate: TimeInterval = 1
    private var roomLevel: Double = 0

    init(sampler: Sampler, fans: FanController, store: CalibrationStore) {
        self.sampler = sampler
        self.fans = fans
        self.store = store
    }

    var isRunning: Bool { if case .running = state { true } else { false } }

    static func estimatedMinutes(gpu: Bool) -> Int {
        let d = UserDefaults.standard.bool(forKey: "calibrationQuick") ? Durations.quick : .normal
        let thermal = Double(d.thermalSteps) * d.thermalEstimate * (gpu ? 2 : 1)
        let total = d.roomSettle + d.room + Double(d.noiseSteps) * (d.noiseSettle + d.noiseMeasure) + thermal + d.coolDown
        return Int((total / 60).rounded(.up))
    }

    func start(target: CalibrationTarget, includeGPU: Bool) {
        guard !isRunning else { return }
        task = Task { await run(target: target, includeGPU: includeGPU) }
    }

    func stop() {
        task?.cancel()
    }

    func reset() {
        if !isRunning { state = .idle }
    }

    // MARK: Run

    private func run(target: CalibrationTarget, includeGPU: Bool) async {
        guard fans.service == .ready else { return fail("Le service des ventilateurs doit être installé.") }
        guard PowerState.isOnACPower else { return fail("Branche le Mac sur secteur.") }
        guard await AudioLevelMeter.requestPermission() else {
            return fail("mStat a besoin du micro (Réglages Système › Confidentialité › Micro).")
        }
        guard let fan = sampler.sensors.fans.first else { return fail("Aucun ventilateur détecté.") }
        let fanIDs = sampler.sensors.fans.map(\.id)

        let d = durations
        estimate = d.roomSettle + d.room + Double(d.noiseSteps) * (d.noiseSettle + d.noiseMeasure)
            + Double(d.thermalSteps) * d.thermalEstimate * (includeGPU ? 2 : 1) + d.coolDown
        started = Date()
        tempTrace = []
        noiseTrace = []

        // Take over: rules paused, fresh temperatures every tick, no sleep.
        fans.pause()
        let previousKeys = sampler.fanControlKeys
        sampler.fanControlKeys = previousKeys ?? []
        let assertion = SleepAssertion(reason: "mStat : étalonnage des ventilateurs")
        wentToSleep = false
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.wentToSleep = true
                self?.task?.cancel()
            }
        }
        defer {
            load.stop()
            meter.stop()
            assertion.release()
            if let o = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
            sampler.fanControlKeys = previousKeys
        }

        do {
            try meter.start()
            let ambient = ambientTemperature()

            // 1. Room reference, fan at its minimum.
            state = .running(.room)
            try await hold(fanIDs, rpm: fan.minRPM, seconds: d.roomSettle)
            meter.resetWindow()
            try await hold(fanIDs, rpm: fan.minRPM, seconds: d.room)
            roomLevel = meter.windowMedian ?? -90

            // 2. Noise sweep, no load.
            var noise: [NoisePoint] = []
            let speeds = (0..<d.noiseSteps).map { fan.minRPM + (fan.maxRPM - fan.minRPM) * Double($0) / Double(max(d.noiseSteps - 1, 1)) }
            for (i, rpm) in speeds.enumerated() {
                state = .running(.noise(step: i + 1, of: speeds.count))
                var level = try await measureNoise(fanIDs, rpm: rpm)
                // A door or a voice: much louder than the previous speed → measure once more.
                if let last = noise.last, level - roomLevel > last.decibels + 10 {
                    level = try await measureNoise(fanIDs, rpm: rpm)
                }
                noise.append(NoisePoint(rpm: rpm, decibels: max(0, level - roomLevel)))
            }
            meter.stop()

            // 3–4. Thermal sweeps under load, fastest speed first.
            var thermal: [CalibrationLoad: [ThermalPoint]] = [:]
            for kind in includeGPU ? [CalibrationLoad.cpu, .gpu] : [.cpu] {
                thermal[kind] = try await thermalSweep(kind, fanIDs: fanIDs, fan: fan)
            }

            // 5. Cool down.
            load.stop()
            state = .running(.coolDown)
            try await hold(fanIDs, rpm: fan.maxRPM, seconds: d.coolDown)
            _ = await fans.client.resetAll()
            fans.resume()

            let record = CalibrationRecord(model: Self.modelIdentifier, systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                                           roomLevel: roomLevel, ambientCelsius: ambient, fanMin: fan.minRPM, fanMax: fan.maxRPM,
                                           noise: noise, thermal: thermal, target: target)
            store.add(record)
            progress = 1
            remaining = 0
            state = .finished(record)
        } catch {
            load.stop()
            // Leave the chip cooler than we found it: fan at maximum briefly, then back to macOS.
            for id in fanIDs { _ = await fans.client.setFan(id, rpm: fan.maxRPM) }
            try? await Task.sleep(for: .seconds(wentToSleep ? 0 : 5))
            _ = await fans.client.resetAll()
            fans.resume()
            if error is CancellationError || Task.isCancelled {
                fail(wentToSleep ? "Étalonnage interrompu : le Mac s'est mis en veille." : "Étalonnage arrêté.")
            } else {
                fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    private func measureNoise(_ ids: [Int], rpm: Double) async throws -> Double {
        try await hold(ids, rpm: rpm, seconds: durations.noiseSettle)
        meter.resetWindow()
        try await hold(ids, rpm: rpm, seconds: durations.noiseMeasure)
        return meter.windowMedian ?? roomLevel
    }

    private func thermalSweep(_ kind: CalibrationLoad, fanIDs: [Int], fan: FanInfo) async throws -> [ThermalPoint] {
        let d = durations
        load.start(kind == .cpu ? .cpu : .gpu)
        defer { load.stop() }
        let speeds = (0..<d.thermalSteps).map {
            fan.maxRPM - (fan.maxRPM - fan.minRPM) * Double($0) / Double(max(d.thermalSteps - 1, 1))
        }
        var points: [ThermalPoint] = []
        for (i, rpm) in speeds.enumerated() {
            state = .running(.thermal(kind, step: i + 1, of: speeds.count))
            var detector = SteadyStateDetector(window: d.thermalWindow, maxSlope: 0.3)
            let stepStart = Date()
            var reachedLimit = false
            while Date().timeIntervalSince(stepStart) < d.thermalMax {
                try await hold(fanIDs, rpm: rpm, seconds: 1)
                let snap = sampler.sensors
                guard let value = kind == .cpu ? snap.cpuAverage : snap.gpuAverage else { continue }
                detector.add(time: Date().timeIntervalSince(stepStart), celsius: value)
                if (snap.cpuMax ?? 0) >= Self.thermalLimit {
                    reachedLimit = true
                    break
                }
                if detector.isSteady { break }
            }
            // A step that ends early shortens the estimate.
            estimate -= max(0, d.thermalEstimate - Date().timeIntervalSince(stepStart))
            let snap = sampler.sensors
            let maxC = (kind == .cpu ? snap.cpuMax : snap.maximum([.gpu])) ?? 0
            points.append(ThermalPoint(rpm: rpm, celsius: detector.settledValue ?? liveTemp ?? 0,
                                       maxCelsius: maxC, steady: detector.isSteady && !reachedLimit))
            // Too hot at this speed: slower speeds would only be hotter.
            if reachedLimit { break }
        }
        return points
    }

    /// Holds every fan at `rpm` for `seconds`, one command per second (also the helper heartbeat),
    /// with the safety checks and live values updated each second.
    private func hold(_ ids: [Int], rpm: Double, seconds: TimeInterval) async throws {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            try Task.checkCancellation()
            for id in ids { _ = await fans.client.setFan(id, rpm: rpm) }
            try checkSafety()
            updateLive()
            try await Task.sleep(for: .seconds(1))
        } while Date() < end
    }

    private func checkSafety() throws {
        let snap = sampler.sensors
        if let hot = snap.cpuMax, hot >= 95 { throw Abort(errorDescription: "Arrêt de sécurité : CPU à \(Int(hot)) °C.") }
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .serious || thermal == .critical {
            throw Abort(errorDescription: "Arrêt de sécurité : macOS signale une surchauffe.")
        }
        if !PowerState.isOnACPower { throw Abort(errorDescription: "Le Mac a été débranché du secteur.") }
    }

    private func updateLive() {
        let snap = sampler.sensors
        liveRPM = snap.fans.first?.rpm ?? 0
        liveTemp = snap.cpuAverage
        if let t = snap.cpuAverage { tempTrace.append(t); if tempTrace.count > 120 { tempTrace.removeFirst() } }
        if meter.isRunning, let level = meter.latest {
            liveNoise = max(0, level - roomLevel)
            if case .running(.room) = state { liveNoise = nil }
            noiseTrace.append(liveNoise ?? 0)
            if noiseTrace.count > 120 { noiseTrace.removeFirst() }
        } else {
            liveNoise = nil
        }
        let elapsed = Date().timeIntervalSince(started)
        progress = min(0.99, elapsed / max(estimate, 1))
        remaining = max(0, estimate - elapsed)
    }

    private func fail(_ message: String) {
        state = .failed(message)
    }

    /// Coolest airflow / ambient sensor at rest: a proxy for the room temperature.
    private func ambientTemperature() -> Double? {
        let candidates = sampler.sensors.temperatures.filter { $0.group == .airflow }
        return candidates.map(\.celsius).filter { $0 > 10 && $0 < 45 }.min()
    }

    static var modelIdentifier: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}
