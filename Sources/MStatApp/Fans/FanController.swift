import AppKit
import Combine
import MStatCore
import MStatLayout

/// Applies the user's fan rules on every sampler tick through the privileged helper.
@MainActor
final class FanController: ObservableObject {
    enum ServiceState: Equatable {
        case notInstalled
        case checking
        case ready
        case outdated
        case unreachable
        case working(String)
        case failed(String)
    }

    struct FanStatus: Identifiable, Equatable {
        var id: Int
        var rpm: Double
        var minRPM: Double
        var maxRPM: Double
        var manual: Bool
        var target: Double?
        var ruleName: String?
        var emergency: Bool
    }

    static let defaultsKey = "fans.v1"

    @Published private(set) var settings: FanSettings
    @Published private(set) var service: ServiceState = .checking
    @Published private(set) var fans: [FanStatus] = []

    private let sampler: Sampler
    /// Also used by the calibration, which drives the fans itself while rules are paused.
    let client = FanHelperClient()
    /// Rules suspended (calibration running): no command is sent.
    private(set) var paused = false
    private let evaluator = FanEvaluator()
    private var arbiters: [Int: FanArbiter] = [:]
    private var lastCommand: [Int: FanArbiter.Command] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(sampler: Sampler) {
        self.sampler = sampler
        settings = FanSettings.load(UserDefaults.standard.data(forKey: Self.defaultsKey))
        sampler.didUpdate
            .sink { [weak self] in self?.tick() }
            .store(in: &cancellables)
        updateSamplingNeeds()
        Task { await refreshService() }
    }

    var isActive: Bool { settings.enabled && service == .ready }

    // MARK: Settings

    func update(_ change: (inout FanSettings) -> Void) {
        var copy = settings
        change(&copy)
        guard copy != settings else { return }
        let wasEnabled = settings.enabled
        settings = copy
        UserDefaults.standard.set(copy.encoded(), forKey: Self.defaultsKey)
        updateSamplingNeeds()
        if wasEnabled && !copy.enabled { Task { await releaseAll() } }
        sampler.tick()
    }

    private func updateSamplingNeeds() {
        guard settings.enabled else {
            sampler.fanControlKeys = nil
            return
        }
        sampler.fanControlKeys = Set(settings.rules.filter(\.enabled).compactMap {
            if case let .key(k) = $0.source { k } else { nil }
        })
    }

    // MARK: Service

    func refreshService() async {
        guard HelperInstaller.isInstalled else {
            service = .notInstalled
            return
        }
        service = .checking
        guard let version = await client.version() else {
            // Installed but rejects us or does not answer: a reinstall fixes both.
            service = .unreachable
            return
        }
        service = version == FanHelper.version ? .ready : .outdated
    }

    func installService() async {
        service = .working("Installation…")
        do {
            try await HelperInstaller.install()
            client.disconnect()
            try? await Task.sleep(for: .milliseconds(500))
            await refreshService()
        } catch {
            service = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func uninstallService() async {
        await releaseAll()
        service = .working("Désinstallation…")
        do {
            try await HelperInstaller.uninstall()
            client.disconnect()
            service = .notInstalled
        } catch {
            service = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: Control loop

    /// Hottest sensor of a group, or one sensor by key.
    func temperature(_ source: SensorSource, in snap: SensorsSnapshot) -> Double? {
        switch source {
        case .cpuAverage: return snap.cpuAverage
        case .cpuMax: return snap.cpuMax
        case .gpuAverage: return snap.gpuAverage
        case let .group(raw):
            guard let group = SensorGroup.from(id: raw) else { return nil }
            return snap.maximum([group])
        case let .key(key):
            return snap.temperatures.first { $0.key == key }?.celsius
        }
    }

    private func tick() {
        let snap = sampler.sensors
        var statuses: [FanStatus] = []
        for fan in snap.fans {
            var status = FanStatus(id: fan.id, rpm: fan.rpm, minRPM: fan.minRPM, maxRPM: fan.maxRPM,
                                   manual: false, target: nil, ruleName: nil, emergency: false)
            if isActive && !paused {
                let decision = evaluator.decide(fan: fan.id, settings: settings,
                                                temperature: { self.temperature($0, in: snap) },
                                                cpuMax: snap.cpuMax, fanMax: fan.maxRPM)
                var arbiter = arbiters[fan.id] ?? FanArbiter()
                let command = arbiter.update(demand: decision.rpm, actualRPM: fan.rpm, emergency: decision.emergency,
                                             respectFloor: settings.keepsMacOSFloor)
                arbiters[fan.id] = arbiter
                send(command, fan: fan.id)
                if case let .manual(rpm) = command {
                    status.manual = true
                    status.target = rpm
                    status.emergency = decision.emergency
                    status.ruleName = decision.emergency ? "Urgence température"
                        : settings.rules.first { $0.id == decision.ruleID }?.name
                }
            }
            statuses.append(status)
        }
        if fans != statuses { fans = statuses }
    }

    /// Manual commands are re-sent every tick: they double as the helper watchdog heartbeat.
    private func send(_ command: FanArbiter.Command, fan: Int) {
        let previous = lastCommand[fan]
        lastCommand[fan] = command
        switch command {
        case let .manual(rpm):
            Task { _ = await client.setFan(fan, rpm: rpm) }
        case .automatic:
            if previous != nil, previous != .automatic { Task { _ = await client.setAutomatic(fan) } }
        }
    }

    /// Suspends the rules; the caller drives the fans through `client` until `resume()`.
    func pause() {
        paused = true
        arbiters = [:]
        lastCommand = [:]
    }

    func resume() {
        paused = false
        arbiters = [:]
        lastCommand = [:]
        sampler.tick()
    }

    private func releaseAll() async {
        guard lastCommand.values.contains(where: { $0 != .automatic }) else { return }
        _ = await client.resetAll()
        arbiters = [:]
        lastCommand = [:]
    }

    /// App quitting: give the fans back to macOS now (the helper watchdog would do it within 10 s).
    func shutdown() {
        guard lastCommand.values.contains(where: { $0 != .automatic }) else { return }
        client.resetAllSynchronously()
    }
}
