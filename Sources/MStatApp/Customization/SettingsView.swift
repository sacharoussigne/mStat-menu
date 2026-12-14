import MStatLayout
import ServiceManagement
import SwiftUI

enum SettingsPage: Hashable {
    case general
    case module(MetricKind)
}

/// Selected settings page, shared so menus and panels can open the window on a given module.
@MainActor
final class SettingsRouter: ObservableObject {
    @Published var page: SettingsPage? = .general
}

/// Settings window: general options, then one page per module to edit its menu bar item and panel.
struct SettingsView: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var router: SettingsRouter

    var body: some View {
        NavigationSplitView {
            List(selection: $router.page) {
                Label("Général", systemImage: "gearshape").tag(SettingsPage.general)
                Section("Modules · glisser pour l'ordre") {
                    ForEach(store.layout.modules) { m in
                        HStack {
                            Label(m.kind.title, systemImage: m.kind.symbol)
                            Spacer()
                            Circle()
                                .fill(m.enabled ? Color.green : Color.secondary.opacity(0.3))
                                .frame(width: 7, height: 7)
                                .help(m.enabled ? "Affiché" : "Masqué")
                        }
                        .tag(SettingsPage.module(m.kind))
                    }
                    .onMove { store.moveModules(from: $0, to: $1) }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            switch router.page {
            case let .module(kind): ModulePage(kind: kind).id(kind)
            default: GeneralPage()
            }
        }
        .frame(minWidth: 780, minHeight: 560)
    }
}

// MARK: - Module page

private struct ModulePage: View {
    let kind: MetricKind
    @EnvironmentObject private var store: LayoutStore

    private var module: ModuleLayout { store.module(kind) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Toggle("", isOn: Binding(get: { module.enabled }, set: { store.setEnabled(kind, $0) }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    Image(systemName: kind.symbol).font(.title2)
                    Text(kind.title).font(.largeTitle.weight(.bold))
                    Spacer()
                    Button("Réinitialiser") { store.reset(kind) }
                        .help("Revenir aux éléments et sections par défaut de ce module")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Barre des menus").font(.headline)
                    Text("Clique sur un élément pour le régler ou le retirer, glisse-le pour le déplacer, « + » pour en ajouter.")
                        .font(.callout).foregroundStyle(.secondary)
                    MenuBarStrip(kind: kind)
                }
                .opacity(module.enabled ? 1 : 0.45)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Panneau détaillé").font(.headline)
                    Text("Coche les sections à afficher, glisse-les pour changer l'ordre. Les données d'une section masquée ne sont pas collectées.")
                        .font(.callout).foregroundStyle(.secondary)
                    SectionsList(kind: kind)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Live preview of the item, one chip per element, like the real menu bar.
private struct MenuBarStrip: View {
    let kind: MetricKind
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        let elements = store.module(kind).elements
        HStack(spacing: 4) {
            if elements.isEmpty {
                Text("Aucun élément").font(.callout).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 6)
            }
            ForEach(elements) { e in
                ElementChip(kind: kind, element: e)
            }
            Menu {
                ForEach(Catalog.entries(for: kind)) { entry in
                    Button {
                        store.addElement(entry.make(), to: kind)
                    } label: {
                        Label(entry.name, systemImage: entry.symbol)
                    }
                }
            } label: {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.leading, 6)
            .help("Ajouter un élément")
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.12)))
        .environment(\.colorScheme, .dark)
    }
}

private struct ElementChip: View {
    let kind: MetricKind
    let element: MenuElement
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var sampler: Sampler
    @State private var editing = false
    @State private var hovering = false

    var body: some View {
        let ctx = MetricReadings.context(for: kind, elements: [element], sampler: sampler)
        let image = MenuBarRenderer.image(MenuBarRenderer.drawings([element], ctx), spacing: 0)
        Image(nsImage: image)
            .renderingMode(.template)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(editing ? 0.22 : hovering ? 0.12 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.white.opacity(editing ? 0.6 : 0), lineWidth: 1))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture { editing = true }
            .help(Catalog.name(of: element, in: kind))
            .draggable(element.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                guard let raw = items.first, let id = UUID(uuidString: raw) else { return false }
                store.moveElement(id, onto: element.id, in: kind)
                return true
            }
            .popover(isPresented: $editing, arrowEdge: .bottom) {
                ElementEditor(kind: kind, element: element)
                    .environmentObject(store)
                    .environment(\.colorScheme, .dark)
            }
    }
}

/// Options of one element, with move and remove actions.
private struct ElementEditor: View {
    let kind: MetricKind
    @State var element: MenuElement
    @EnvironmentObject private var store: LayoutStore
    @Environment(\.dismiss) private var dismiss

    private var caption: Binding<String> {
        Binding(get: { element.caption ?? "" }, set: { element.caption = $0.isEmpty ? nil : $0 })
    }

    private var metricPicker: some View {
        Picker("Valeur", selection: Binding(get: { element.metric ?? Catalog.metrics(for: kind)[0] },
                                             set: { element.metric = $0 })) {
            ForEach(Catalog.metrics(for: kind), id: \.self) { Text($0.title).tag($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Catalog.name(of: element, in: kind))
                .font(.headline)
                .frame(maxWidth: .infinity)
            Form {
                switch element.kind {
                case .label:
                    TextField("Texte", text: caption)
                    Toggle("Lettres verticales", isOn: Binding(get: { element.vertical ?? true },
                                                               set: { element.vertical = $0 }))
                case .value:
                    metricPicker
                    Picker("Au-dessus", selection: Binding(get: { element.secondary }, set: { element.secondary = $0 })) {
                        Text("Libellé").tag(Metric?.none)
                        ForEach(Catalog.metrics(for: kind), id: \.self) { Text($0.title).tag(Metric?.some($0)) }
                    }
                    if element.secondary == nil {
                        TextField("Libellé", text: caption, prompt: Text("aucun"))
                    }
                case .bar:
                    metricPicker
                    TextField("Libellé", text: caption, prompt: Text("aucun"))
                case .verticalBar, .ring, .history:
                    metricPicker
                case .icon, .cores, .rates:
                    Text("Pas de réglage pour cet élément.").foregroundStyle(.secondary)
                }
            }
            .formStyle(.columns)

            HStack {
                Button { store.shiftElement(element.id, by: -1, in: kind) } label: {
                    Label("Gauche", systemImage: "chevron.left")
                }
                Spacer()
                Button { store.shiftElement(element.id, by: 1, in: kind) } label: {
                    Label("Droite", systemImage: "chevron.right")
                }
            }
            Button(role: .destructive) {
                store.removeElement(element.id, from: kind)
                dismiss()
            } label: {
                Text("Retirer l'élément").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(16)
        .frame(width: 290)
        .onChange(of: element) { _, new in store.updateElement(new, in: kind) }
    }
}

private struct SectionsList: View {
    let kind: MetricKind
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        let sections = store.module(kind).sections
        List {
            ForEach(sections, id: \.id) { s in
                HStack {
                    Toggle(isOn: Binding(get: { s.visible },
                                         set: { store.setSection(s.id, visible: $0, in: kind) })) {
                        Text(s.id.title)
                    }
                    .toggleStyle(.checkbox)
                    Spacer()
                    Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
            .onMove { store.moveSections(from: $0, to: $1, in: kind) }
        }
        .listStyle(.bordered(alternatesRowBackgrounds: true))
        .scrollDisabled(true)
        .frame(height: CGFloat(sections.count) * 28 + 10)
    }
}

// MARK: - General page

private struct GeneralPage: View {
    @EnvironmentObject private var store: LayoutStore
    @AppStorage(Settings.refreshKey) private var refresh = 2.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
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
            Section("Barre des menus") {
                Slider(value: Binding(get: { store.layout.spacing }, set: { store.setSpacing($0.rounded()) }),
                       in: 0...8, step: 1) {
                    Text("Espace entre éléments")
                } minimumValueLabel: { Text("0") } maximumValueLabel: { Text("8") }
                Text("L'ordre des modules dans la barre suit la liste à gauche.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Général")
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
