import SwiftUI

struct DiskPanel: View {
    @EnvironmentObject var sampler: Sampler

    var body: some View {
        let d = sampler.disk
        PanelContainer {
            PanelHeader(title: "Disque", value: d.main.map { Fmt.percent($0.usedFraction) } ?? "–")

            SectionTitle("Volumes")
            ForEach(d.volumes) { v in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(v.name).font(.callout)
                        Spacer()
                        Text("\(Fmt.diskBytes(v.available)) libres")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    UsageBar(fraction: v.usedFraction)
                    Text("\(Fmt.diskBytes(v.used)) utilisés sur \(Fmt.diskBytes(v.total))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            SectionTitle("Activité")
            InfoRow(label: "Lecture", value: Fmt.rate(d.readBytesPerSec), color: .blue)
            Sparkline(values: sampler.readHistory.values, color: .blue)
            InfoRow(label: "Écriture", value: Fmt.rate(d.writeBytesPerSec), color: .red)
            Sparkline(values: sampler.writeHistory.values, color: .red)
        }
    }
}
