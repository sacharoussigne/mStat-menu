import SwiftUI

struct MemoryPanel: View {
    @EnvironmentObject var sampler: Sampler

    private var pressure: (String, Color) {
        switch sampler.memory.pressureLevel {
        case 4: ("Critique", .red)
        case 2: ("Élevée", .orange)
        default: ("Normale", .green)
        }
    }

    var body: some View {
        let m = sampler.memory
        PanelContainer {
            PanelHeader(title: "Mémoire", value: Fmt.percent(m.usedFraction))
            Sparkline(values: sampler.memoryHistory.values, maxValue: 1, color: .purple)
            InfoRow(label: "Utilisée", value: "\(Fmt.bytes(m.used)) / \(Fmt.bytes(m.total))")
            InfoRow(label: "Pression", value: pressure.0, color: pressure.1)

            SectionTitle("Répartition")
            InfoRow(label: "Applications", value: Fmt.bytes(m.app), color: .blue)
            InfoRow(label: "Câblée", value: Fmt.bytes(m.wired), color: .orange)
            InfoRow(label: "Compressée", value: Fmt.bytes(m.compressed), color: .purple)
            InfoRow(label: "Fichiers en cache", value: Fmt.bytes(m.cached), color: .gray)
            InfoRow(label: "Swap", value: "\(Fmt.bytes(m.swapUsed)) / \(Fmt.bytes(m.swapTotal))",
                    color: m.swapUsed > 0 ? .red : .gray)

            SectionTitle("Processus")
            ForEach(sampler.topMemory) { p in
                InfoRow(label: p.name, value: Fmt.bytes(p.memory))
            }
        }
    }
}
