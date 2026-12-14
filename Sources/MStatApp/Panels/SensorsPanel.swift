import MStatCore
import SwiftUI

struct SensorsPanel: View {
    @EnvironmentObject var sampler: Sampler
    @State private var showOthers = false

    private let mainGroups: [SensorGroup] = [.cpuPerformance, .cpuEfficiency, .gpu, .ssd, .battery, .wireless]

    var body: some View {
        let s = sampler.sensors
        PanelContainer {
            PanelHeader(title: "Températures", value: Fmt.temp(s.cpuAverage))
            Sparkline(values: sampler.cpuTempHistory.values, maxValue: 110, minValue: 20, color: .orange)

            SectionTitle("Ventilateurs")
            if s.fans.isEmpty {
                Text("Aucun ventilateur détecté").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(s.fans) { fan in
                VStack(alignment: .leading, spacing: 3) {
                    InfoRow(label: "Ventilateur \(fan.id + 1)\(fan.manualMode ? " (manuel)" : "")",
                            value: Fmt.rpm(fan.rpm))
                    UsageBar(fraction: fan.fraction, color: .teal)
                    Text(String(format: "min %.0f · max %.0f · cible %.0f", fan.minRPM, fan.maxRPM, fan.targetRPM))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if !sampler.fanHistory.values.isEmpty {
                Sparkline(values: sampler.fanHistory.values,
                          maxValue: s.fans.first?.maxRPM, color: .teal)
            }

            SectionTitle("Capteurs (moyenne / max)")
            ForEach(mainGroups, id: \.self) { g in
                if let avg = s.average([g]), let mx = s.maximum([g]) {
                    InfoRow(label: g.rawValue,
                            value: String(format: "%.0f / %.0f °C", avg, mx), color: tempColor(mx))
                }
            }

            DisclosureGroup("Tous les capteurs SMC (\(s.temperatures.count))", isExpanded: $showOthers) {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(s.temperatures.sorted { $0.celsius > $1.celsius }) { t in
                            InfoRow(label: "\(t.key) · \(t.group.rawValue)", value: Fmt.temp(t.celsius), font: .caption)
                        }
                    }
                }
                .frame(height: 180)
            }
            .font(.callout)
        }
    }
}
