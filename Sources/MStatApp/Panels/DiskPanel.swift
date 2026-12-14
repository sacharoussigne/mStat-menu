import SwiftUI

struct DiskPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme

    var body: some View {
        let d = sampler.disk
        PanelContainer {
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

            Card {
                HStack {
                    bigRate(d.readBytesPerSec, label: "Lecture", color: theme.read)
                    Spacer()
                    bigRate(d.writeBytesPerSec, label: "Écriture", color: theme.write)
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

            Card("Processus", trailing: "Lecture      Écriture") {
                if sampler.topDisk.isEmpty {
                    Text("Aucune activité disque").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(sampler.topDisk) { p in
                    ProcessRow(process: p, values: [short(p.diskRead), short(p.diskWrite)])
                }
            }
        }
    }

    private func bigRate(_ bps: Double, label: String, color: Color) -> some View {
        let (value, unit) = Fmt.rateParts(bps)
        return VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                Text(unit).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            LegendRow(color: color, label: label, value: "").fixedSize()
        }
    }

    private func short(_ bps: Double) -> String { bps > 0 ? Fmt.rate(bps) : "–" }
}
