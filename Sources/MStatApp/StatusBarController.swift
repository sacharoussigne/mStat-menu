import AppKit
import Combine
import MStatCore
import SwiftUI

/// Draws the two-line menu bar label (small caption over value), as a template image.
enum StatusRenderer {
    static func image(top: String, bottom: String, width: CGFloat) -> NSImage {
        let height: CGFloat = 22
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let topAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8, weight: .semibold),
                .paragraphStyle: style, .foregroundColor: NSColor.black,
            ]
            let bottomAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                .paragraphStyle: style, .foregroundColor: NSColor.black,
            ]
            (top as NSString).draw(in: NSRect(x: 0, y: 11.5, width: width, height: 10), withAttributes: topAttrs)
            (bottom as NSString).draw(in: NSRect(x: 0, y: -0.5, width: width, height: 13), withAttributes: bottomAttrs)
            return true
        }
        image.isTemplate = true
        return image
    }
}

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
        sampler.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshLabels() }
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
        refreshLabels()
    }

    private func refreshLabels() {
        // objectWillChange fires before the new values are set: read them on the next run loop pass.
        DispatchQueue.main.async { [weak self] in self?.drawLabels() }
    }

    private func drawLabels() {
        for (kind, item) in items {
            item.button?.image = label(for: kind)
        }
    }

    private func label(for kind: MetricKind) -> NSImage {
        switch kind {
        case .cpu:
            return StatusRenderer.image(top: "CPU", bottom: Self.pct(sampler.cpu.total), width: 34)
        case .memory:
            return StatusRenderer.image(top: "RAM", bottom: Self.pct(sampler.memory.usedFraction), width: 34)
        case .disk:
            return StatusRenderer.image(top: "SSD", bottom: Self.pct(sampler.disk.main?.usedFraction ?? 0), width: 34)
        case .sensors:
            let temp = sampler.sensors.cpuAverage.map { String(format: "%.0f°", $0) } ?? "–"
            let fan = sampler.sensors.fans.first.map { String(format: "%.0f rpm", $0.rpm) } ?? "CPU"
            return StatusRenderer.image(top: fan, bottom: temp, width: 42)
        }
    }

    private static func pct(_ f: Double) -> String { String(format: "%.0f%%", f * 100) }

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
        }
    }
}
