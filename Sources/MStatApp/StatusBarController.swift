import AppKit
import Combine
import MStatCore
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let sampler: Sampler
    private var items: [MetricKind: NSStatusItem] = [:]
    private var popovers: [MetricKind: NSPopover] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(sampler: Sampler) {
        self.sampler = sampler
        super.init()
        syncVisibility()
        sampler.didUpdate
            .sink { [weak self] _ in self?.drawLabels() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncVisibility() }
            .store(in: &cancellables)
    }

    /// Add or remove status items to match settings. Created right-to-left so CPU ends up leftmost.
    func syncVisibility() {
        for kind in MetricKind.allCases.reversed() {
            let enabled = Settings.isEnabled(kind)
            if enabled, items[kind] == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "mstat.\(kind.rawValue)"
                item.button?.target = self
                item.button?.action = #selector(togglePopover(_:))
                item.button?.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
                item.button?.imagePosition = .imageOnly
                items[kind] = item
            } else if !enabled, let item = items[kind] {
                popovers[kind]?.performClose(nil)
                NSStatusBar.system.removeStatusItem(item)
                items[kind] = nil
            }
        }
        drawLabels(force: true)
    }

    /// Last drawn content per item: the image is rebuilt only when what it shows changes.
    private var drawnKeys: [MetricKind: String] = [:]

    private func drawLabels(force: Bool = false) {
        for (kind, item) in items {
            let style = MenuBarStyle.current(for: kind)
            let content = content(for: kind)
            let key = content.drawKey(style)
            if !force, drawnKeys[kind] == key { continue }
            drawnKeys[kind] = key
            item.button?.image = MenuBarRenderer.image(style, content)
        }
    }

    private func content(for kind: MetricKind) -> MenuBarContent {
        switch kind {
        case .cpu:
            return MenuBarContent(caption: "CPU", value: Self.pct(sampler.cpu.total),
                                  fraction: sampler.cpu.total, history: sampler.cpuHistory.values)
        case .memory:
            return MenuBarContent(caption: "MEM", value: Self.pct(sampler.memory.usedFraction),
                                  fraction: sampler.memory.usedFraction, history: sampler.memoryHistory.values)
        case .disk:
            let used = sampler.disk.main?.usedFraction ?? 0
            let io = zip(sampler.readHistory.values, sampler.writeHistory.values).map(+)
            let peak = max(io.max() ?? 0, 1)
            return MenuBarContent(caption: "SSD", value: Self.pct(used), fraction: used,
                                  history: io.map { $0 / peak })
        case .network:
            let n = sampler.network
            return MenuBarContent(caption: Fmt.rate(n.uploadBytesPerSec), value: Fmt.rate(n.downloadBytesPerSec),
                                  fraction: 0, history: [])
        case .sensors:
            let s = sampler.sensors
            let temp = s.cpuAverage
            let fan = s.fans.first
            return MenuBarContent(
                // Rounded to 50 rpm: the reading jitters by a few rpm every tick, each change costs a redraw.
                caption: fan.map { $0.rpm > 0 ? String(format: "%.0f rpm", ($0.rpm / 50).rounded() * 50) : "FAN OFF" } ?? "CPU",
                value: temp.map { String(format: "%.0f°", $0) } ?? "–",
                fraction: temp.map(Theme.temperatureFraction) ?? 0,
                history: sampler.cpuTempHistory.values.map(Theme.temperatureFraction))
        }
    }

    private static func pct(_ f: Double) -> String {
        String(format: "%.0f%%", (f.isFinite ? min(max(f, 0), 1) : 0) * 100)
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        guard let raw = sender.identifier?.rawValue, let kind = MetricKind(rawValue: raw) else { return }
        if let open = popovers[kind], open.isShown {
            open.performClose(sender)
            return
        }
        let popover = popovers[kind] ?? makePopover(kind)
        popovers[kind] = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func makePopover(_ kind: MetricKind) -> NSPopover {
        let root: AnyView = switch kind {
        case .cpu: AnyView(CPUPanel())
        case .memory: AnyView(MemoryPanel())
        case .disk: AnyView(DiskPanel())
        case .network: AnyView(NetworkPanel())
        case .sensors: AnyView(SensorsPanel())
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        let host = NSHostingController(rootView: root.environmentObject(sampler))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        return popover
    }

    nonisolated func popoverWillShow(_ notification: Notification) {
        MainActor.assumeIsolated {
            sampler.detailsVisible += 1
            sampler.tick()
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            sampler.detailsVisible = max(0, sampler.detailsVisible - 1)
            // Drop the closed panel: a hidden SwiftUI hierarchy would still recompute on every tick.
            if let closed = notification.object as? NSPopover,
               let kind = popovers.first(where: { $0.value === closed })?.key {
                closed.contentViewController = nil
                popovers[kind] = nil
            }
        }
    }
}
