import MStatLayout
import SwiftUI

struct MemoryPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme

    var body: some View {
        SectionedPanel(kind: .memory) { id in
            switch id {
            case .memGauges: memGaugesSection
            case .memBreakdown: memBreakdownSection
            case .memProcesses: memProcessesSection
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var memGaugesSection: some View {
        let m = sampler.memory
        let total = Double(max(m.total, 1))
        Card {
            EvenRow {
                RingGauge(fraction: m.pressure, color: theme.level(m.pressure),
                          value: Fmt.percentNumber(m.pressure), unit: "%", caption: "Pression", size: 104)
                RingGauge(segments: [
                    RingSegment(fraction: Double(m.app) / total, color: theme.app),
                    RingSegment(fraction: Double(m.wired) / total, color: theme.wired),
                    RingSegment(fraction: Double(m.compressed) / total, color: theme.compressed),
                ], value: Fmt.percentNumber(m.usedFraction), unit: "%", caption: "Mémoire", size: 104)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var memBreakdownSection: some View {
        let m = sampler.memory
        let total = Double(max(m.total, 1))
        Card(trailing: "\(Fmt.bytes(m.used)) / \(Fmt.bytes(m.total))") {
            LegendRow(color: theme.app, label: "Applications", value: Fmt.bytes(m.app))
            LegendRow(color: theme.wired, label: "Câblée", value: Fmt.bytes(m.wired))
            LegendRow(color: theme.compressed, label: "Compressée", value: Fmt.bytes(m.compressed))
            LegendRow(color: theme.cached, label: "Fichiers en cache", value: Fmt.bytes(m.cached))
            LegendRow(color: theme.track, label: "Libre", value: Fmt.bytes(m.free))
            Divider()
            LegendRow(color: nil, label: "Swap", value: "\(Fmt.bytes(m.swapUsed)) / \(Fmt.bytes(m.swapTotal))",
                      valueColor: m.swapUsed > 0 ? theme.system : nil)
        }
    }

    @ViewBuilder private var memProcessesSection: some View {
        let m = sampler.memory
        let total = Double(max(m.total, 1))
        Card("Processus", trailing: "Mémoire") {
            ForEach(sampler.topMemory) { p in
                ProcessRow(process: p, values: [Fmt.bytes(p.memory)])
            }
            Text("Comme le Moniteur d'activité : inclut la mémoire compressée et le swap, donc le total peut dépasser la RAM.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    
    }
}
