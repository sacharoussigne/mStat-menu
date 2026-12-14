import MStatLayout
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: Hashable {
    case general
    case themes
    case fans
    case module(MetricKind)
}

/// Selected settings page, shared so menus and panels can open the window on a given module.
@MainActor
final class SettingsRouter: ObservableObject {
    @Published var page: SettingsPage? = .general
}

/// Settings window: icon sidebar, then a page per section. Dark custom look tinted by the theme.
struct SettingsView: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var router: SettingsRouter

    private var accent: Color { Theme.preset(store.layout.themeID).accent }
    private var tint: Color { Theme.preset(store.layout.themeID).panelTint ?? accent.opacity(0.5) }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(accent: accent)
            ZStack {
                SettingsStyle.background
                RadialGradient(colors: [tint.opacity(0.35), .clear], center: .topLeading,
                               startRadius: 20, endRadius: 650)
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                Group {
                    switch router.page ?? .general {
                    case .general: GeneralPage(accent: accent)
                    case .themes: ThemesPage(accent: accent)
                    case .fans: FansPage(accent: accent)
                    case let .module(kind): ModulePage(kind: kind, accent: accent).id(kind)
                    }
                }
                .transition(.opacity)
            }
            .ignoresSafeArea()
        }
        .frame(minWidth: 900, minHeight: 640)
        .environment(\.colorScheme, .dark)
        .tint(accent)
        .animation(.easeOut(duration: 0.2), value: router.page)
        .animation(.easeOut(duration: 0.3), value: store.layout.themeID)
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var router: SettingsRouter
    @State private var drag = ReorderDrag<MetricKind>()

    var body: some View {
        VStack(spacing: 10) {
            Color.clear.frame(height: 30)   // traffic lights
            tile(.general, symbol: "gearshape.fill", title: "Général")
            tile(.themes, symbol: "paintpalette.fill", title: "Thèmes")
            tile(.fans, symbol: "fan.fill", title: "Ventilateurs")
            Capsule().fill(Color.white.opacity(0.12)).frame(width: 32, height: 2).padding(.vertical, 4)
            let modules = store.layout.modules
            ForEach(Array(modules.enumerated()), id: \.element.kind) { index, m in
                tile(.module(m.kind), symbol: m.kind.symbol, title: m.kind.title, enabled: m.enabled)
                    .reorderable(id: m.kind, index: index, count: modules.count, pitch: 62, drag: $drag) { from, to in
                        store.moveModules(from: IndexSet(integer: from), to: ReorderMath.moveDestination(from: from, to: to))
                    }
            }
            Spacer()
            Text("Glisse les modules\npour l'ordre")
                .font(.system(size: 9))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.35))
                .padding(.bottom, 14)
        }
        .frame(width: 88)
        .frame(maxHeight: .infinity)
        .background(SettingsStyle.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1) }
    }

    private func tile(_ page: SettingsPage, symbol: String, title: String, enabled: Bool? = nil) -> some View {
        let selected = (router.page ?? .general) == page
        return SidebarTile(symbol: symbol, title: title, selected: selected, enabled: enabled, accent: accent)
            .onTapGesture { router.page = page }
    }
}

private struct SidebarTile: View {
    var symbol: String
    var title: String
    var selected: Bool
    var enabled: Bool?
    var accent: Color
    @State private var hovering = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? accent.opacity(0.85) : Color.white.opacity(hovering ? 0.08 : 0))
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(selected ? 1 : (enabled == false ? 0.35 : 0.85)))
        }
        .frame(width: 52, height: 52)
        .overlay(alignment: .leading) {
            if enabled == true {
                Circle().fill(.white).frame(width: 6, height: 6).offset(x: -16)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(title)
    }
}

// MARK: - Page header

struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 30, weight: .bold))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer()
            trailing
        }
    }
}

// MARK: - Module page

private struct ModulePage: View {
    let kind: MetricKind
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var sampler: Sampler
    @State private var lightPreview = false

    private var module: ModuleLayout { store.module(kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Toggle("", isOn: Binding(get: { module.enabled }, set: { store.setEnabled(kind, $0) }))
                    .toggleStyle(PillToggleStyle(accent: accent, large: true))
                    .fixedSize()
                    .help(module.enabled ? "Masquer ce module" : "Afficher ce module")
                PageHeader(title: kind.title, subtitle: module.enabled ? nil : "Masqué dans la barre des menus") {
                    Button("Réinitialiser") { store.reset(kind) }
                        .buttonStyle(SoftButtonStyle())
                        .help("Éléments et sections par défaut")
                }
            }
            .padding(.top, 36)

            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    EditorBar(kind: kind, accent: accent, light: $lightPreview)
                        .opacity(module.enabled ? 1 : 0.5)
                    ScrollView(showsIndicators: false) {
                        panelPreview
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(width: 344)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        SectionsCard(kind: kind, accent: accent)
                        ColorsCard(kind: kind, accent: accent)
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 28)
        .onAppear { sampler.previewPanel = kind; sampler.tick() }
        .onDisappear { if sampler.previewPanel == kind { sampler.previewPanel = nil } }
    }

    private var panelPreview: some View {
        return ThemedPanel(kind: kind)
            .environment(\.isPanelPreview, true)
            .environment(\.colorScheme, store.layout.appearance == .light ? .light : .dark)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            .padding(.bottom, 24)
            .allowsHitTesting(true)
    }
}

/// Live preview of the menu bar item: one chip per element, "+" to add.
private struct EditorBar: View {
    let kind: MetricKind
    var accent: Color
    @Binding var light: Bool
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        let elements = store.module(kind).elements
        HStack(spacing: 4) {
            Button { light.toggle() } label: {
                Image(systemName: "circle.lefthalf.filled").font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(light ? .black : .white)
            .help("Aperçu sur barre claire / sombre")
            .padding(.trailing, 6)

            Spacer(minLength: 0)
            if elements.isEmpty {
                Text("Aucun élément").font(.system(size: 12)).foregroundStyle((light ? Color.black : .white).opacity(0.5))
            }
            ForEach(elements) { e in
                ElementChip(kind: kind, element: e, light: light, accent: accent)
            }
            Menu {
                ForEach(Catalog.entries(for: kind)) { entry in
                    Button { store.addElement(entry.make(), to: kind) } label: {
                        Label(entry.name, systemImage: entry.symbol)
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(light ? .black : .white)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.leading, 8)
            .help("Ajouter un élément")
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(light ? Color(white: 0.86) : Color(white: 0.16)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }
}

private struct ElementChip: View {
    let kind: MetricKind
    let element: MenuElement
    var light: Bool
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var sampler: Sampler
    @State private var editing = false
    @State private var hovering = false

    var body: some View {
        let layout = store.layout
        let ink: NSColor = light ? .black : .white
        let ctx = MetricReadings.context(for: kind, elements: [element], sampler: sampler, layout: layout, ink: ink)
        let image = MenuBarRenderer.image(MenuBarRenderer.drawings([element], ctx), spacing: 0, template: false)
        Image(nsImage: image)
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill((light ? Color.black : .white).opacity(editing ? 0.16 : hovering ? 0.09 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(accent.opacity(editing ? 0.9 : 0), lineWidth: 1.5))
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
                ElementEditor(kind: kind, element: element, accent: accent)
                    .environmentObject(store)
                    .environment(\.colorScheme, .dark)
            }
    }
}

/// Options of one element: content, color, position, removal.
private struct ElementEditor: View {
    let kind: MetricKind
    @State var element: MenuElement
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @Environment(\.dismiss) private var dismiss

    private enum ColorChoice: Hashable { case automatic, mono, theme, custom }

    private var colorChoice: Binding<ColorChoice> {
        Binding(get: {
            switch element.colorMode {
            case .automatic: .automatic
            case .monochrome: .mono
            case .theme: .theme
            case .custom: .custom
            }
        }, set: { choice in
            switch choice {
            case .automatic: element.colorMode = .automatic
            case .mono: element.colorMode = .monochrome
            case .theme: element.colorMode = .theme
            case .custom:
                if case .custom = element.colorMode { return }
                element.colorMode = .custom(Theme.preset(store.layout.themeID).accent.hexString)
            }
        })
    }

    private var customColor: Binding<Color> {
        Binding(get: {
            if case let .custom(hex) = element.colorMode, let c = Color(hex: hex) { return c }
            return accent
        }, set: { element.colorMode = .custom($0.hexString) })
    }

    private var caption: Binding<String> {
        Binding(get: { element.caption ?? "" }, set: { element.caption = $0.isEmpty ? nil : $0 })
    }

    private var metric: Binding<Metric> {
        Binding(get: { element.metric ?? Catalog.metrics(for: kind)[0] }, set: { element.metric = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(kind.title) — \(Catalog.name(of: element, in: kind))")
                .font(.system(size: 13, weight: .bold))
                .frame(maxWidth: .infinity)

            VStack(spacing: 8) {
                switch element.kind {
                case .label:
                    row("Texte") { TextField("", text: caption).textFieldStyle(.roundedBorder).frame(width: 120) }
                    row("Lettres verticales") {
                        Toggle("", isOn: Binding(get: { element.vertical ?? true }, set: { element.vertical = $0 }))
                            .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
                    }
                case .value:
                    row("Valeur") { metricMenu }
                    row("Au-dessus") {
                        Picker("", selection: Binding(get: { element.secondary }, set: { element.secondary = $0 })) {
                            Text("Libellé").tag(Metric?.none)
                            ForEach(Catalog.metrics(for: kind), id: \.self) { Text($0.title).tag(Metric?.some($0)) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    if element.secondary == nil {
                        row("Libellé") {
                            TextField("aucun", text: caption).textFieldStyle(.roundedBorder).frame(width: 120)
                        }
                    }
                case .bar:
                    row("Valeur") { metricMenu }
                    row("Libellé") { TextField("aucun", text: caption).textFieldStyle(.roundedBorder).frame(width: 120) }
                case .verticalBar, .ring, .history:
                    row("Valeur") { metricMenu }
                case .icon, .cores, .rates:
                    EmptyView()
                }
                row("Couleur") {
                    Picker("", selection: colorChoice) {
                        Text("Auto").tag(ColorChoice.automatic)
                        Text("Mono").tag(ColorChoice.mono)
                        Text("Thème").tag(ColorChoice.theme)
                        Text("Perso").tag(ColorChoice.custom)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 190)
                }
                if case .custom = element.colorMode {
                    row("Teinte") { ColorPicker("", selection: customColor, supportsOpacity: false).labelsHidden() }
                }
            }

            HStack {
                Button { store.shiftElement(element.id, by: -1, in: kind) } label: {
                    Label("Gauche", systemImage: "chevron.left")
                }
                .buttonStyle(SoftButtonStyle())
                Spacer()
                Button { store.shiftElement(element.id, by: 1, in: kind) } label: {
                    Label("Droite", systemImage: "chevron.right")
                }
                .buttonStyle(SoftButtonStyle())
            }
            Button {
                store.removeElement(element.id, from: kind)
                dismiss()
            } label: {
                Text("Retirer l'élément").frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle(tint: Color(hex: "#FF4D5E")!, prominent: true))
        }
        .padding(16)
        .frame(width: 320)
        .onChange(of: element) { _, new in store.updateElement(new, in: kind) }
    }

    private var metricMenu: some View {
        Picker("", selection: metric) {
            ForEach(Catalog.metrics(for: kind), id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden().fixedSize()
    }

    private func row<C: View>(_ label: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.75))
            Spacer()
            control()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(SettingsStyle.row))
    }
}

/// Panel cards: visibility switch and drag to reorder.
private struct SectionsCard: View {
    let kind: MetricKind
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @State private var drag = ReorderDrag<SectionID>()

    var body: some View {
        SettingsCard(title: "Sections du panneau", accent: accent) {
            Text("Les données d'une section masquée ne sont pas collectées.")
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
            let sections = store.module(kind).sections
            VStack(spacing: 6) {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, s in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.white.opacity(0.35))
                        Toggle(isOn: Binding(get: { s.visible },
                                             set: { store.setSection(s.id, visible: $0, in: kind) })) {
                            Text(s.id.title).font(.system(size: 13))
                                .foregroundStyle(.white.opacity(s.visible ? 1 : 0.45))
                        }
                        .toggleStyle(PillToggleStyle(accent: accent))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: drag.id == s.id ? 0.2 : 0.14)))
                    .contentShape(Rectangle())
                    .reorderable(id: s.id, index: index, count: sections.count, pitch: 44, drag: $drag) { from, to in
                        store.moveSections(from: IndexSet(integer: from), to: ReorderMath.moveDestination(from: from, to: to), in: kind)
                    }
                }
            }
        }
    }
}

/// Per-module color overrides on top of the theme.
private struct ColorsCard: View {
    let kind: MetricKind
    var accent: Color
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        let overrides = store.module(kind).colors ?? [:]
        let theme = store.theme(for: kind)
        SettingsCard(title: "Couleurs", accent: accent,
                     trailing: overrides.isEmpty ? nil : AnyView(
                        Button("Couleurs du thème") { store.resetColors(kind) }.buttonStyle(SoftButtonStyle()))) {
            VStack(spacing: 6) {
                ForEach(Catalog.colorRoles(for: kind), id: \.role) { item in
                    HStack(spacing: 10) {
                        Circle().fill(theme.color(item.role)).frame(width: 10, height: 10)
                        Text(item.label).font(.system(size: 13))
                        if overrides[item.role] != nil {
                            Text("perso").font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                        }
                        Spacer()
                        if overrides[item.role] != nil {
                            Button { store.setColor(item.role, hex: nil, in: kind) } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.6))
                            .help("Revenir à la couleur du thème")
                        }
                        ColorPicker("", selection: Binding(get: { theme.color(item.role) },
                                                           set: { store.setColor(item.role, hex: $0.hexString, in: kind) }),
                                    supportsOpacity: false)
                            .labelsHidden()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 9).fill(SettingsStyle.row))
                }
            }
        }
    }
}

// MARK: - Themes page

private struct ThemesPage: View {
    var accent: Color
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: "Thèmes", subtitle: "Couleurs des panneaux et de la barre des menus.") { EmptyView() }
                    .padding(.top, 36)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    ForEach(ThemeID.allCases) { id in
                        ThemeCard(id: id, selected: store.layout.themeID == id)
                            .onTapGesture { store.setTheme(id) }
                    }
                }
                SettingsCard(title: "Affichage", accent: accent) {
                    settingRow("Barre des menus en couleur",
                               detail: "Les éléments en « Auto » prennent les couleurs du thème.") {
                        Toggle("", isOn: Binding(get: { store.layout.isMenuBarColored },
                                                 set: { store.setColoredMenuBar($0) }))
                            .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
                    }
                    settingRow("Apparence des panneaux", detail: nil) {
                        PillPicker(selection: Binding(get: { store.layout.appearance },
                                                      set: { store.setPanelAppearance($0) }),
                                   options: PanelAppearance.allCases.map { ($0, $0.title) }, accent: accent)
                    }
                }
                Text("Chaque module peut aussi remplacer des couleurs du thème dans sa page (carte « Couleurs »).")
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }
}

private struct ThemeCard: View {
    let id: ThemeID
    var selected: Bool
    @State private var hovering = false

    private static let sample: [Double] = [0.2, 0.35, 0.3, 0.55, 0.4, 0.7, 0.5, 0.8, 0.6, 0.45, 0.65, 0.9, 0.55, 0.7]

    var body: some View {
        let t = Theme.preset(id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Self.sample.indices, id: \.self) { i in
                    let v = Self.sample[i]
                    VStack(spacing: 0) {
                        Rectangle().fill(t.system).frame(height: 34 * v * 0.3)
                        Rectangle().fill(t.user).frame(height: 34 * v * 0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 36, alignment: .bottom)
            HStack(spacing: 5) {
                ForEach(0..<6, id: \.self) { i in
                    Circle()
                        .trim(from: 0, to: [0.7, 0.5, 0.85, 0.4, 0.6, 0.75][i])
                        .stroke(i < 3 ? t.efficiency : t.performance, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .background(Circle().stroke(Color.white.opacity(0.12), lineWidth: 2.5))
                        .frame(width: 14, height: 14)
                }
            }
            HStack {
                Text(id.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(t.accent)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [(t.panelTint ?? Color(white: 0.2)).opacity(0.9), Color(white: 0.1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(selected ? t.accent : Color.white.opacity(hovering ? 0.25 : 0.08), lineWidth: selected ? 2 : 1))
        .shadow(color: selected ? t.accent.opacity(0.35) : .clear, radius: 10, y: 4)
        .scaleEffect(hovering ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
    }
}

// MARK: - General page

private struct GeneralPage: View {
    var accent: Color
    @EnvironmentObject private var store: LayoutStore
    @AppStorage(Settings.refreshKey) private var refresh = 2.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Général", subtitle: "mStat · moniteur système de la barre des menus") { EmptyView() }
                    .padding(.top, 36)
                SettingsCard(title: "Mesures", accent: accent) {
                    settingRow("Rafraîchissement", detail: "Plus lent = moins de CPU consommé par mStat.") {
                        PillPicker(selection: $refresh, options: [(1.0, "1 s"), (2.0, "2 s"), (5.0, "5 s")], accent: accent)
                    }
                }
                UpdatesCard(accent: accent)
                SettingsCard(title: "Démarrage", accent: accent) {
                    settingRow("Lancer à l'ouverture de session", detail: loginError) {
                        Toggle("", isOn: $launchAtLogin)
                            .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
                            .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                    }
                }
                SettingsCard(title: "Barre des menus", accent: accent) {
                    settingRow("Espace entre éléments", detail: "\(Int(store.layout.spacing)) pt") {
                        Slider(value: Binding(get: { store.layout.spacing }, set: { store.setSpacing($0.rounded()) }),
                               in: 0...8, step: 1)
                            .frame(width: 180)
                    }
                    settingRow("Ordre des modules", detail: "Glisse les icônes de la barre latérale.") { EmptyView() }
                    settingRow("Clic droit sur un élément", detail: "Ouvre ce menu de réglages ou quitte mStat.") { EmptyView() }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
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

/// Current version, automatic checks, and the available update with its notes and install button.
private struct UpdatesCard: View {
    var accent: Color
    @EnvironmentObject private var updater: Updater

    var body: some View {
        SettingsCard(title: "Mises à jour", accent: accent) {
            settingRow("Version \(updater.currentVersion)", detail: statusText) {
                switch updater.state {
                case .checking:
                    ProgressView().controlSize(.small)
                case .downloading, .installing:
                    EmptyView()
                default:
                    HStack(spacing: 8) {
                        Button("Nouveautés") { NotificationCenter.default.post(name: .showWhatsNew, object: nil) }
                            .buttonStyle(SoftButtonStyle())
                            .help("Notes de la version installée")
                        Button("Rechercher") { Task { await updater.check(userInitiated: true) } }
                            .buttonStyle(SoftButtonStyle())
                    }
                }
            }
            settingRow("Vérifier automatiquement", detail: "Au lancement puis toutes les 6 heures, sur GitHub.") {
                Toggle("", isOn: Binding(get: { updater.autoCheck }, set: { updater.autoCheck = $0 }))
                    .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
            }
            if let update = updater.available {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(accent)
                        Text("mStat \(update.version) est disponible").font(.system(size: 14, weight: .semibold))
                        Spacer()
                    }
                    if !update.notes.isEmpty {
                        ScrollView {
                            Text(notes(update.notes))
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 140)
                    }
                    switch updater.state {
                    case let .downloading(progress):
                        ProgressView(value: progress) { Text("Téléchargement…").font(.system(size: 11.5)) }
                            .tint(accent)
                    case .installing:
                        HStack { ProgressView().controlSize(.small); Text("Installation et redémarrage…").font(.system(size: 12)) }
                    default:
                        HStack {
                            Button("Installer et relancer") { Task { await updater.install() } }
                                .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                            Button("Notes sur GitHub") { NSWorkspace.shared.open(Updater.releasesPage) }
                                .buttonStyle(SoftButtonStyle())
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(accent.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent.opacity(0.35)))
            }
            if case let .failed(message) = updater.state {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(message).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Button("Page des versions") { NSWorkspace.shared.open(Updater.releasesPage) }
                        .buttonStyle(SoftButtonStyle())
                }
            }
        }
    }

    private var statusText: String? {
        switch updater.state {
        case .checking: "Recherche…"
        case let .upToDate(date): "À jour · vérifié \(date.formatted(.relative(presentation: .named)))"
        case .available: "Une nouvelle version est disponible"
        default: nil
        }
    }

    private func notes(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
    }
}

/// Label + optional detail on the left, control on the right.
func settingRow<C: View>(_ label: String, detail: String?, @ViewBuilder control: () -> C) -> some View {
    HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 13, weight: .medium))
            if let detail {
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
            }
        }
        Spacer()
        control()
    }
    .padding(.horizontal, 12)
    .frame(minHeight: 46)
    .background(RoundedRectangle(cornerRadius: 10).fill(SettingsStyle.row))
}
