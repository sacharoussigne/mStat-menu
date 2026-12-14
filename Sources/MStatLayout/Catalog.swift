import Foundation

/// What the "+" menu offers for a module, and which panel cards it has.
public struct CatalogEntry: Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var symbol: String
    public var template: MenuElement

    /// A fresh element (new id) to append to a layout.
    public func make() -> MenuElement {
        var e = template
        e.id = UUID()
        return e
    }
}

public enum Catalog {
    public static func sections(for kind: MetricKind) -> [SectionID] {
        switch kind {
        case .cpu: [.cpuGraph, .cpuCores, .cpuGPU, .cpuProcesses]
        case .memory: [.memGauges, .memBreakdown, .memProcesses]
        case .disk: [.diskVolumes, .diskActivity, .diskProcesses]
        case .network: [.netRates, .netInterface, .netAddresses, .netPublicIP, .netTotals]
        case .sensors: [.sensorsGauges, .sensorsFan, .sensorsTemps, .sensorsAll]
        }
    }

    /// Color roles a module uses, with the label shown in its "Couleurs" settings.
    public static func colorRoles(for kind: MetricKind) -> [(role: ColorRole, label: String)] {
        switch kind {
        case .cpu: [(.accent, "Titres"), (.user, "Utilisateur"), (.system, "Système"),
                    (.efficiency, "Cœurs efficacité"), (.performance, "Cœurs performance"), (.gpu, "GPU")]
        case .memory: [(.accent, "Titres"), (.app, "Applications"), (.wired, "Câblée"),
                       (.compressed, "Compressée"), (.cached, "Cache")]
        case .disk: [(.accent, "Titres"), (.read, "Lecture"), (.write, "Écriture")]
        case .network: [(.accent, "Titres"), (.write, "Envoi"), (.read, "Réception")]
        case .sensors: [(.accent, "Titres"), (.fan, "Ventilateur")]
        }
    }

    /// Metrics that make sense for elements of this module (pickers in the element editor).
    public static func metrics(for kind: MetricKind) -> [Metric] {
        switch kind {
        case .cpu: [.cpuTotal, .cpuTemp, .gpuUsage, .gpuTemp]
        case .memory: [.memUsed, .memPressure]
        case .disk: [.diskUsed, .diskIO, .diskRead, .diskWrite]
        case .network: [.netUp, .netDown]
        case .sensors: [.cpuTemp, .gpuTemp, .fanRPM]
        }
    }

    public static func entries(for kind: MetricKind) -> [CatalogEntry] {
        func e(_ name: String, _ symbol: String, _ element: MenuElement) -> CatalogEntry {
            CatalogEntry(name: name, symbol: symbol, template: element)
        }
        let label = { (text: String) in e("Libellé", "textformat", MenuElement(.label, caption: text, vertical: true)) }
        let icon = e("Icône", kind.symbol, MenuElement(.icon))
        switch kind {
        case .cpu:
            return [label("CPU"), icon,
                    e("Pourcentage", "percent", MenuElement(.value, metric: .cpuTotal)),
                    e("Historique", "chart.bar.fill", MenuElement(.history, metric: .cpuTotal)),
                    e("Cœurs", "square.grid.3x3.fill", MenuElement(.cores)),
                    e("Anneau", "circle.dashed", MenuElement(.ring, metric: .cpuTotal)),
                    e("Température", "thermometer.medium", MenuElement(.value, metric: .cpuTemp, caption: "CPU")),
                    e("GPU", "cpu.fill", MenuElement(.value, metric: .gpuUsage, caption: "GPU"))]
        case .memory:
            return [label("MEM"), icon,
                    e("Pourcentage", "percent", MenuElement(.value, metric: .memUsed, caption: "MEM")),
                    e("Barre", "rectangle.fill", MenuElement(.bar, metric: .memUsed, caption: "MEM")),
                    e("Barre verticale", "rectangle.portrait.fill", MenuElement(.verticalBar, metric: .memUsed)),
                    e("Anneau", "circle.dashed", MenuElement(.ring, metric: .memUsed)),
                    e("Pression", "gauge.medium", MenuElement(.value, metric: .memPressure, caption: "PRESS.")),
                    e("Historique", "chart.bar.fill", MenuElement(.history, metric: .memUsed))]
        case .disk:
            return [label("SSD"), icon,
                    e("Occupation", "percent", MenuElement(.value, metric: .diskUsed, caption: "SSD")),
                    e("Barre", "rectangle.fill", MenuElement(.bar, metric: .diskUsed, caption: "SSD")),
                    e("Barre verticale", "rectangle.portrait.fill", MenuElement(.verticalBar, metric: .diskUsed)),
                    e("Lecture", "arrow.down.doc", MenuElement(.value, metric: .diskRead, caption: "LECT.")),
                    e("Écriture", "arrow.up.doc", MenuElement(.value, metric: .diskWrite, caption: "ÉCR.")),
                    e("Activité", "chart.bar.fill", MenuElement(.history, metric: .diskIO))]
        case .network:
            return [icon,
                    e("Débits", "arrow.up.arrow.down", MenuElement(.rates)),
                    e("Envoi", "arrow.up", MenuElement(.value, metric: .netUp, caption: "ENVOI")),
                    e("Réception", "arrow.down", MenuElement(.value, metric: .netDown, caption: "RÉCEP.")),
                    e("Graphe réception", "chart.bar.fill", MenuElement(.history, metric: .netDown))]
        case .sensors:
            return [label("TMP"), icon,
                    e("Temp CPU", "thermometer.medium", MenuElement(.value, metric: .cpuTemp, caption: "CPU")),
                    e("Temp GPU", "thermometer.medium", MenuElement(.value, metric: .gpuTemp, caption: "GPU")),
                    e("Ventilateur", "fan", MenuElement(.value, metric: .fanRPM, caption: "FAN")),
                    e("Temp + ventilateur", "thermometer.and.liquid.waves",
                      MenuElement(.value, metric: .cpuTemp, secondary: .fanRPM)),
                    e("Anneau temp", "circle.dashed", MenuElement(.ring, metric: .cpuTemp))]
        }
    }

    /// Display name of an element, from the catalog entry it matches.
    public static func name(of element: MenuElement, in kind: MetricKind) -> String {
        if let match = entries(for: kind).first(where: {
            $0.template.kind == element.kind && $0.template.metric == element.metric
                && $0.template.secondary == element.secondary
        }) { return match.name }
        switch element.kind {
        case .label: return "Libellé"
        case .icon: return "Icône"
        case .value: return element.metric?.title ?? "Valeur"
        case .bar: return "Barre"
        case .verticalBar: return "Barre verticale"
        case .history: return "Historique"
        case .cores: return "Cœurs"
        case .ring: return "Anneau"
        case .rates: return "Débits"
        }
    }
}
