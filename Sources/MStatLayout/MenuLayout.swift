import Foundation

/// One menu bar module.
public enum MetricKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case cpu, memory, disk, network, sensors
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: "CPU & GPU"
        case .memory: "Mémoire"
        case .disk: "Disque"
        case .network: "Réseau"
        case .sensors: "Capteurs"
        }
    }

    /// SF Symbol used in settings and by the menu bar "Icône" element.
    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "arrow.up.arrow.down"
        case .sensors: "fan"
        }
    }

    /// Legacy `show.<kind>` boolean from the first settings version.
    public var legacyDefaultsKey: String { "show.\(rawValue)" }
}

/// A value an element can display.
public enum Metric: String, Codable, CaseIterable, Sendable {
    case cpuTotal, cpuTemp, gpuUsage, gpuTemp
    case memUsed, memPressure
    case diskUsed, diskIO, diskRead, diskWrite
    case netUp, netDown
    case fanRPM

    public var title: String {
        switch self {
        case .cpuTotal: "Utilisation CPU"
        case .cpuTemp: "Température CPU"
        case .gpuUsage: "Utilisation GPU"
        case .gpuTemp: "Température GPU"
        case .memUsed: "Mémoire utilisée"
        case .memPressure: "Pression mémoire"
        case .diskUsed: "Occupation disque"
        case .diskIO: "Activité disque"
        case .diskRead: "Lecture disque"
        case .diskWrite: "Écriture disque"
        case .netUp: "Envoi"
        case .netDown: "Réception"
        case .fanRPM: "Ventilateur"
        }
    }

    public var usesSensors: Bool { self == .cpuTemp || self == .gpuTemp || self == .fanRPM }
    public var usesDiskIO: Bool { self == .diskIO || self == .diskRead || self == .diskWrite }
    public var usesNetwork: Bool { self == .netUp || self == .netDown }
}

public enum ElementKind: String, Codable, Sendable {
    case label        // text caption, optionally vertical letters
    case icon         // module SF Symbol
    case value        // metric as text, optional small caption or secondary metric above
    case bar          // horizontal capsule, optional caption above
    case verticalBar  // vertical capsule
    case history      // framed bar graph of recent values
    case cores        // one bar per CPU core
    case ring         // circular gauge
    case rates        // "↑ up" over "↓ down" (network)
}

/// One element of a menu bar item. Optional fields keep old saved layouts decodable.
public struct MenuElement: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ElementKind
    public var metric: Metric?
    public var caption: String?
    public var secondary: Metric?
    public var vertical: Bool?
    /// See `ElementColor` (nil = automatic).
    public var color: String?

    public var colorMode: ElementColor {
        get { ElementColor(stored: color) }
        set { color = newValue.stored }
    }

    public init(_ kind: ElementKind, metric: Metric? = nil, caption: String? = nil,
                secondary: Metric? = nil, vertical: Bool? = nil, id: UUID = UUID()) {
        self.id = id
        self.kind = kind
        self.metric = metric
        self.caption = caption
        self.secondary = secondary
        self.vertical = vertical
    }

    /// Metrics this element needs to be drawn.
    public var metrics: [Metric] {
        switch kind {
        case .rates: [.netUp, .netDown]
        case .cores: [.cpuTotal]
        default: [metric, secondary].compactMap { $0 }
        }
    }
}

/// Cards of a detail panel.
public enum SectionID: String, Codable, CaseIterable, Sendable {
    case cpuGraph, cpuCores, cpuGPU, cpuProcesses
    case memGauges, memBreakdown, memProcesses
    case diskVolumes, diskActivity, diskProcesses
    case netRates, netInterface, netAddresses, netPublicIP, netTotals
    case sensorsGauges, sensorsFan, sensorsTemps, sensorsAll

    public var title: String {
        switch self {
        case .cpuGraph: "Graphe CPU"
        case .cpuCores: "Cœurs"
        case .cpuGPU: "GPU"
        case .cpuProcesses, .memProcesses, .diskProcesses: "Processus"
        case .memGauges: "Jauges"
        case .memBreakdown: "Répartition"
        case .diskVolumes: "Volumes"
        case .diskActivity: "Activité"
        case .netRates: "Débits"
        case .netInterface: "Interface"
        case .netAddresses: "Adresses IP"
        case .netPublicIP: "IP publique"
        case .netTotals: "Totaux"
        case .sensorsGauges: "Jauges"
        case .sensorsFan: "Ventilateur"
        case .sensorsTemps: "Températures"
        case .sensorsAll: "Tous les capteurs"
        }
    }

    public var isProcesses: Bool { self == .cpuProcesses || self == .memProcesses || self == .diskProcesses }
}

public struct PanelSection: Codable, Equatable, Sendable {
    public var id: SectionID
    public var visible: Bool
    public init(_ id: SectionID, visible: Bool = true) { self.id = id; self.visible = visible }
}

public struct ModuleLayout: Codable, Equatable, Identifiable, Sendable {
    public var kind: MetricKind
    public var enabled: Bool
    public var elements: [MenuElement]
    public var sections: [PanelSection]
    /// Per-module color overrides: role → "#RRGGBB".
    public var colors: [ColorRole: String]?
    public var id: MetricKind { kind }

    public init(kind: MetricKind, enabled: Bool = true, elements: [MenuElement], sections: [PanelSection]) {
        self.kind = kind
        self.enabled = enabled
        self.elements = elements
        self.sections = sections
    }

    public func isVisible(_ section: SectionID) -> Bool {
        sections.first { $0.id == section }?.visible ?? false
    }

    public var visibleSections: [SectionID] { sections.filter(\.visible).map(\.id) }

    /// Default layout of one module: reproduces the first hard-coded design.
    public static func standard(_ kind: MetricKind) -> ModuleLayout {
        let elements: [MenuElement] = switch kind {
        case .cpu: [MenuElement(.label, caption: "CPU", vertical: true), MenuElement(.history, metric: .cpuTotal)]
        case .memory: [MenuElement(.bar, metric: .memUsed, caption: "MEM")]
        case .disk: [MenuElement(.bar, metric: .diskUsed, caption: "SSD")]
        case .network: [MenuElement(.rates)]
        case .sensors: [MenuElement(.value, metric: .cpuTemp, secondary: .fanRPM)]
        }
        return ModuleLayout(kind: kind, elements: elements,
                            sections: Catalog.sections(for: kind).map { PanelSection($0) })
    }

    /// Adds sections introduced after this layout was saved, keeps the user's order for the others.
    mutating func addMissingSections() {
        for id in Catalog.sections(for: kind) where !sections.contains(where: { $0.id == id }) {
            sections.append(PanelSection(id))
        }
        sections.removeAll { !Catalog.sections(for: kind).contains($0.id) }
    }
}

public struct MenuLayout: Codable, Equatable, Sendable {
    /// Array order is the menu bar order, left to right.
    public var modules: [ModuleLayout]
    /// Gap between elements of one item, in points.
    public var elementSpacing: Double?
    public var theme: ThemeID?
    public var panelAppearance: PanelAppearance?
    /// Draw menu bar elements in theme colors instead of monochrome (elements set to automatic).
    public var coloredMenuBar: Bool?

    public init(modules: [ModuleLayout], elementSpacing: Double? = nil) {
        self.modules = modules
        self.elementSpacing = elementSpacing
    }

    public static var standard: MenuLayout { MenuLayout(modules: MetricKind.allCases.map(ModuleLayout.standard)) }

    public var spacing: Double { elementSpacing ?? 3 }
    public var themeID: ThemeID { theme ?? .system }
    public var appearance: PanelAppearance { panelAppearance ?? .auto }
    public var isMenuBarColored: Bool { coloredMenuBar ?? false }

    public func module(_ kind: MetricKind) -> ModuleLayout {
        modules.first { $0.kind == kind } ?? .standard(kind)
    }

    public var enabledKinds: [MetricKind] { modules.filter(\.enabled).map(\.kind) }

    /// Decodes a saved layout; falls back to the default one, migrating the legacy show/hide booleans.
    public static func load(from data: Data?, legacyEnabled: (MetricKind) -> Bool?) -> MenuLayout {
        if let data, var layout = try? JSONDecoder().decode(MenuLayout.self, from: data) {
            for kind in MetricKind.allCases where !layout.modules.contains(where: { $0.kind == kind }) {
                layout.modules.append(.standard(kind))
            }
            for i in layout.modules.indices { layout.modules[i].addMissingSections() }
            return layout
        }
        var layout = MenuLayout.standard
        for i in layout.modules.indices {
            if let enabled = legacyEnabled(layout.modules[i].kind) { layout.modules[i].enabled = enabled }
        }
        return layout
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
}
