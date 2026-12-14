import MStatLayout
import SwiftUI

struct DiskPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme

    var body: some View {
        SectionedPanel(kind: .disk) { id in
            switch id {
            case .diskVolumes: diskVolumesSection
            case .diskActivity: diskActivitySection
            case .diskProcesses: diskProcessesSection
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var diskVolumesSection: some View {
        let d = sampler.disk
        Card {
            ForEach(d.volumes) { v in
                HStack(spacing: 10) {
                    RingGauge(fraction: v.usedFraction, color: theme.level(v.usedFraction),
                              value: Fmt.percentNumber(v.usedFraction), size: 38, lineWidth: 3.5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(v.name).font(.system(size: 13, weight: .medium))
                        Text("\(Fmt.diskBytes(v.available)) disponibles sur \(Fmt.diskBytes(v.total))")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder private var diskActivitySection: some View {
        let d = sampler.disk
        Card {
            HStack {
                BigRate(bytesPerSec: d.readBytesPerSec, label: "Lecture", color: theme.read)
                Spacer()
                BigRate(bytesPerSec: d.writeBytesPerSec, label: "Écriture", color: theme.write)
            }
            .padding(.horizontal, 16)
            MirroredBars(up: sampler.readHistory.values, down: sampler.writeHistory.values,
                         upColor: theme.read, downColor: theme.write)
            HStack {
                Text("Pic lecture \(Fmt.rate(sampler.readHistory.values.max() ?? 0))")
                Spacer()
                Text("Pic écriture \(Fmt.rate(sampler.writeHistory.values.max() ?? 0))")
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var diskProcessesSection: some View {
        let d = sampler.disk
        Card("Processus", trailing: "Lecture      Écriture") {
            if sampler.topDisk.isEmpty {
                Text("Aucune activité disque").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sampler.topDisk) { p in
                ProcessRow(process: p, values: [short(p.diskRead), short(p.diskWrite)])
            }
        }
    
    }

    private func short(_ bps: Double) -> String { bps > 0 ? Fmt.rate(bps) : "–" }
}
