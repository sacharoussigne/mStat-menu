import AppKit
import MStatLayout
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var sampler: Sampler!
    private var store: LayoutStore!
    private let router = SettingsRouter()
    private let updater = Updater()
    private var whatsNew: WhatsNewController!
    private var fanController: FanController!
    private let calibrationStore = CalibrationStore()
    private var calibrationRunner: CalibrationRunner!
    private let calibrationWindow = CalibrationWindowController()
    private var statusBar: StatusBarController!
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.migrateLegacyDomain()
        Settings.register()
        store = LayoutStore()
        sampler = Sampler()
        fanController = FanController(sampler: sampler)
        calibrationRunner = CalibrationRunner(sampler: sampler, fans: fanController, store: calibrationStore)
        NotificationCenter.default.addObserver(forName: .openCalibration, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showCalibration() }
        }
        statusBar = StatusBarController(sampler: sampler, store: store, updater: updater, fans: fanController)
        updater.start()
        whatsNew = WhatsNewController { [weak self] in
            Theme.preset(self?.store.layout.themeID ?? .system).accent
        }
        whatsNew.showIfUpdated()
        NotificationCenter.default.addObserver(forName: .showWhatsNew, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.whatsNew.showCurrent() }
        }
        NotificationCenter.default.addObserver(forName: .openSettings, object: nil, queue: .main) { [weak self] note in
            let kind = note.object as? MetricKind
            MainActor.assumeIsolated { self?.showSettings(kind) }
        }
    }

    /// Drop the closed settings window: its live previews would keep redrawing on every tick.
    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard (notification.object as? NSWindow) === settingsWindow else { return }
            settingsWindow?.contentViewController = nil
            settingsWindow = nil
        }
    }

    private func showCalibration() {
        let accent = Theme.preset(store.layout.themeID).accent
        calibrationWindow.show(CalibrationView(accent: accent)
            .environmentObject(calibrationRunner).environmentObject(calibrationStore)
            .environmentObject(fanController).environmentObject(sampler))
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.flush()
        calibrationRunner?.stop()
        fanController?.shutdown()
    }

    private func showSettings(_ kind: MetricKind?) {
        router.page = kind.map(SettingsPage.module) ?? .general
        if settingsWindow == nil {
            let root = SettingsView().environmentObject(store).environmentObject(sampler)
                .environmentObject(router).environmentObject(updater).environmentObject(fanController)
                .environmentObject(calibrationStore)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.title = "Réglages mStat"
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            // Not movable by background: it would steal drags meant to reorder sections, elements and modules.
            window.isMovableByWindowBackground = false
            window.backgroundColor = NSColor(white: 0.075, alpha: 1)
            window.appearance = NSAppearance(named: .darkAqua)
            window.setContentSize(NSSize(width: 960, height: 680))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@main
enum MStatMain {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
            app.run()
        }
    }
}
