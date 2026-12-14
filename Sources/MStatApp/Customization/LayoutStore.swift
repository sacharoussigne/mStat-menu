import Foundation
import MStatLayout

/// Owns the user layout (menu bar elements, panel sections, module order) and persists it.
@MainActor
final class LayoutStore: ObservableObject {
    static let defaultsKey = "layout.v1"

    @Published private(set) var layout: MenuLayout
    private let defaults: UserDefaults
    private var pendingSave: DispatchWorkItem?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        layout = MenuLayout.load(from: defaults.data(forKey: Self.defaultsKey)) { kind in
            defaults.object(forKey: kind.legacyDefaultsKey) as? Bool
        }
    }

    func module(_ kind: MetricKind) -> ModuleLayout { layout.module(kind) }

    /// Theme of a module: global preset plus the module's color overrides.
    func theme(for kind: MetricKind) -> Theme {
        Theme.resolved(layout.themeID, overrides: layout.module(kind).colors)
    }

    // MARK: Mutations

    private func edit(_ change: (inout MenuLayout) -> Void) {
        var copy = layout
        change(&copy)
        guard copy != layout else { return }
        layout = copy
        scheduleSave()
    }

    private func editModule(_ kind: MetricKind, _ change: (inout ModuleLayout) -> Void) {
        edit { l in
            if let i = l.modules.firstIndex(where: { $0.kind == kind }) { change(&l.modules[i]) }
        }
    }

    func setEnabled(_ kind: MetricKind, _ enabled: Bool) {
        editModule(kind) { $0.enabled = enabled }
    }

    func moveModules(from source: IndexSet, to destination: Int) {
        edit { $0.modules.move(fromOffsets: source, toOffset: destination) }
    }

    func addElement(_ element: MenuElement, to kind: MetricKind) {
        editModule(kind) { $0.elements.append(element) }
    }

    func removeElement(_ id: UUID, from kind: MetricKind) {
        editModule(kind) { $0.elements.removeAll { $0.id == id } }
    }

    func updateElement(_ element: MenuElement, in kind: MetricKind) {
        editModule(kind) { m in
            if let i = m.elements.firstIndex(where: { $0.id == element.id }) { m.elements[i] = element }
        }
    }

    /// Moves an element by `offset` positions (-1 = left, +1 = right).
    func shiftElement(_ id: UUID, by offset: Int, in kind: MetricKind) {
        editModule(kind) { m in
            guard let i = m.elements.firstIndex(where: { $0.id == id }) else { return }
            let j = min(max(0, i + offset), m.elements.count - 1)
            m.elements.swapAt(i, j)
        }
    }

    /// Drag and drop: puts `id` at the position of `target`.
    func moveElement(_ id: UUID, onto target: UUID, in kind: MetricKind) {
        editModule(kind) { m in
            guard id != target, let from = m.elements.firstIndex(where: { $0.id == id }),
                  let to = m.elements.firstIndex(where: { $0.id == target }) else { return }
            let element = m.elements.remove(at: from)
            m.elements.insert(element, at: to)
        }
    }

    func setSection(_ id: SectionID, visible: Bool, in kind: MetricKind) {
        editModule(kind) { m in
            if let i = m.sections.firstIndex(where: { $0.id == id }) { m.sections[i].visible = visible }
        }
    }

    func moveSections(from source: IndexSet, to destination: Int, in kind: MetricKind) {
        editModule(kind) { $0.sections.move(fromOffsets: source, toOffset: destination) }
    }

    func reset(_ kind: MetricKind) {
        editModule(kind) { m in
            let enabled = m.enabled
            m = .standard(kind)
            m.enabled = enabled
        }
    }

    func setTheme(_ id: ThemeID) {
        edit { $0.theme = id }
    }

    func setPanelAppearance(_ a: PanelAppearance) {
        edit { $0.panelAppearance = a }
    }

    func setColoredMenuBar(_ on: Bool) {
        edit { $0.coloredMenuBar = on }
    }

    /// nil hex removes the override (back to the theme color).
    func setColor(_ role: ColorRole, hex: String?, in kind: MetricKind) {
        editModule(kind) { m in
            var colors = m.colors ?? [:]
            colors[role] = hex
            m.colors = colors.isEmpty ? nil : colors
        }
    }

    func resetColors(_ kind: MetricKind) {
        editModule(kind) { $0.colors = nil }
    }

    func setSpacing(_ spacing: Double) {
        edit { $0.elementSpacing = spacing }
    }

    // MARK: Persistence

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let data = self.layout.encoded() else { return }
                self.defaults.set(data, forKey: Self.defaultsKey)
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Writes immediately (app termination).
    func flush() {
        pendingSave?.perform()
        pendingSave = nil
    }
}
