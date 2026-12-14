import AppKit
import Combine
import MStatCore
import MStatLayout
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let sampler: Sampler
    private let store: LayoutStore
    private var items: [MetricKind: NSStatusItem] = [:]
    /// Enabled modules in menu bar order, as currently created.
    private var itemOrder: [MetricKind] = []
    private var popovers: [MetricKind: NSPopover] = [:]
    private var cancellables = Set<AnyCancellable>()
    /// Last drawn content per item: the image is rebuilt only when what it shows changes.
    private var drawnKeys: [MetricKind: String] = [:]
    private var appearanceObservation: NSKeyValueObservation?

    private let updater: Updater

    private let fans: FanController

    init(sampler: Sampler, store: LayoutStore, updater: Updater, fans: FanController) {
        self.updater = updater
        self.fans = fans
        self.sampler = sampler
        self.store = store
        super.init()
        apply(store.layout)
        // @Published emits before the property changes: use the value it carries.
        store.$layout
            .dropFirst()
            .sink { [weak self] layout in self?.apply(layout) }
            .store(in: &cancellables)
        sampler.didUpdate
            .sink { [weak self] _ in self?.drawLabels() }
            .store(in: &cancellables)
    }

    /// Colored items are not templates: their outline/text color must follow the menu bar (light/dark).
    /// KVO on effectiveAppearance also fires when the image is replaced: redraw only on a real
    /// light/dark change, otherwise every redraw would trigger another one (endless loop).
    private func observeMenuBarAppearance() {
        lastMenuBarDark = items.values.first.map(isDark)
        appearanceObservation = items.values.first?.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, let item = self.items.values.first else { return }
                let dark = self.isDark(item)
                guard dark != self.lastMenuBarDark else { return }
                self.lastMenuBarDark = dark
                self.drawLabels(force: true)
            }
        }
    }

    private var lastMenuBarDark: Bool?

    private func isDark(_ item: NSStatusItem) -> Bool {
        item.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func menuBarInk(_ item: NSStatusItem) -> NSColor {
        isDark(item) ? .white : .black
    }

    private func apply(_ layout: MenuLayout) {
        let changedNeeds = sampler.layout != layout
        sampler.layout = layout
        let order = layout.enabledKinds
        if order != itemOrder { rebuildItems(order) }
        drawLabels(force: true, layout: layout)
        if changedNeeds { sampler.tick() }   // newly shown data appears without waiting a tick
    }

    /// Recreates all items so the menu bar follows the order chosen in settings.
    /// New status items appear left of existing ones, so they are created right-to-left.
    private func rebuildItems(_ order: [MetricKind]) {
        for (kind, item) in items {
            popovers[kind]?.performClose(nil)
            NSStatusBar.system.removeStatusItem(item)
        }
        items = [:]
        drawnKeys = [:]
        for kind in MetricKind.allCases {
            // Positions saved after a ⌘-drag would override the order chosen in settings.
            UserDefaults.standard.removeObject(forKey: "NSStatusItem Preferred Position mstat.\(kind.rawValue)")
        }
        for kind in order.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "mstat.\(kind.rawValue)"
            item.button?.target = self
            item.button?.action = #selector(togglePopover(_:))
            item.button?.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
            item.button?.imagePosition = .imageOnly
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            items[kind] = item
        }
        itemOrder = order
        observeMenuBarAppearance()
    }

    private func drawLabels(force: Bool = false, layout: MenuLayout? = nil) {
        let layout = layout ?? store.layout
        for (kind, item) in items {
            let elements = layout.module(kind).elements
            let colored = MetricReadings.needsColor(elements, layout: layout)
            let ctx = MetricReadings.context(for: kind, elements: elements, sampler: sampler, layout: layout,
                                             ink: colored ? menuBarInk(item) : nil)
            let drawings = MenuBarRenderer.drawings(elements, ctx)
            let key = MenuBarRenderer.key(drawings) + "|\(layout.spacing)"
            if !force, drawnKeys[kind] == key { continue }
            drawnKeys[kind] = key
            item.button?.image = MenuBarRenderer.image(drawings, spacing: layout.spacing, template: ctx.isTemplate)
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        guard let raw = sender.identifier?.rawValue, let kind = MetricKind(rawValue: raw) else { return }
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(for: kind, from: sender)
            return
        }
        if let open = popovers[kind], open.isShown {
            open.performClose(sender)
            return
        }
        let popover = popovers[kind] ?? makePopover(kind)
        popovers[kind] = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showContextMenu(for kind: MetricKind, from button: NSStatusBarButton) {
        popovers[kind]?.performClose(nil)
        let menu = NSMenu()
        let module = NSMenuItem(title: "Personnaliser \(kind.title)…", action: #selector(openModuleSettings(_:)),
                                keyEquivalent: "")
        module.representedObject = kind.rawValue
        module.target = self
        menu.addItem(module)
        let settings = NSMenuItem(title: "Réglages…", action: #selector(openGeneralSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let update: NSMenuItem
        if let available = updater.available {
            update = NSMenuItem(title: "Mise à jour \(available.version) disponible…",
                                action: #selector(showUpdate), keyEquivalent: "")
            update.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
        } else {
            update = NSMenuItem(title: "Rechercher des mises à jour…", action: #selector(checkForUpdates),
                                keyEquivalent: "")
        }
        update.target = self
        menu.addItem(update)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quitter mStat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    @objc private func openModuleSettings(_ sender: NSMenuItem) {
        openSettings((sender.representedObject as? String).flatMap(MetricKind.init(rawValue:)))
    }

    @objc private func openGeneralSettings() {
        openSettings()
    }

    /// Update details and the install button live in Settings › Général.
    @objc private func showUpdate() {
        openSettings()
    }

    @objc private func checkForUpdates() {
        openSettings()
        Task { await updater.check(userInitiated: true) }
    }

    private func makePopover(_ kind: MetricKind) -> NSPopover {
        let root = ThemedPanel(kind: kind)
        let popover = NSPopover()
        switch store.layout.appearance {
        case .auto: popover.appearance = nil
        case .light: popover.appearance = NSAppearance(named: .aqua)
        case .dark: popover.appearance = NSAppearance(named: .darkAqua)
        }
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        let host = NSHostingController(rootView: root.environmentObject(sampler).environmentObject(store)
            .environmentObject(updater).environmentObject(fans))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        return popover
    }

    private func kind(of notification: Notification) -> MetricKind? {
        guard let popover = notification.object as? NSPopover else { return nil }
        return popovers.first(where: { $0.value === popover })?.key
    }

    nonisolated func popoverWillShow(_ notification: Notification) {
        MainActor.assumeIsolated {
            sampler.openPanel = kind(of: notification)
            sampler.tick()
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let kind = kind(of: notification) else { return }
            if sampler.openPanel == kind { sampler.openPanel = nil }
            // Drop the closed panel: a hidden SwiftUI hierarchy would still recompute on every tick.
            popovers[kind]?.contentViewController = nil
            popovers[kind] = nil
        }
    }
}
