import Foundation
import ServiceManagement
import SwiftUI

enum MetricKind: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network, sensors
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Mémoire"
        case .disk: "Disque"
        case .network: "Réseau"
        case .sensors: "Températures et ventilateur"
        }
    }

    var defaultsKey: String { "show.\(rawValue)" }
}

enum Settings {
    static let refreshKey = "refreshInterval"

    static func register() {
        var defaults: [String: Any] = [refreshKey: 2.0]
        for k in MetricKind.allCases { defaults[k.defaultsKey] = true }
        UserDefaults.standard.register(defaults: defaults)
    }

    static func isEnabled(_ kind: MetricKind) -> Bool {
        UserDefaults.standard.bool(forKey: kind.defaultsKey)
    }

    static var refreshInterval: TimeInterval {
        max(1, UserDefaults.standard.double(forKey: refreshKey))
    }
}

struct SettingsView: View {
    @AppStorage(MetricKind.cpu.defaultsKey) private var showCPU = true
    @AppStorage(MetricKind.memory.defaultsKey) private var showMemory = true
    @AppStorage(MetricKind.disk.defaultsKey) private var showDisk = true
    @AppStorage(MetricKind.network.defaultsKey) private var showNetwork = true
    @AppStorage(MetricKind.sensors.defaultsKey) private var showSensors = true
    @AppStorage(Settings.refreshKey) private var refresh = 2.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Barre des menus") {
                Toggle(MetricKind.cpu.title, isOn: $showCPU)
                Toggle(MetricKind.memory.title, isOn: $showMemory)
                Toggle(MetricKind.disk.title, isOn: $showDisk)
                Toggle(MetricKind.network.title, isOn: $showNetwork)
                Toggle(MetricKind.sensors.title, isOn: $showSensors)
            }
            Section("Général") {
                Picker("Rafraîchissement", selection: $refresh) {
                    Text("1 s").tag(1.0)
                    Text("2 s").tag(2.0)
                    Text("5 s").tag(5.0)
                }
                Toggle("Lancer à l'ouverture de session", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Text("Astuce : ⌘ + glisser pour réordonner les éléments dans la barre des menus.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize()
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Impossible : \(error.localizedDescription) (lancer depuis mStat.app)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
