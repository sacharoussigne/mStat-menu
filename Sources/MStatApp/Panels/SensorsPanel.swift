import MStatLayout
import MStatCore
import SwiftUI

struct SensorsPanel: View {
    @EnvironmentObject var sampler: Sampler
    @EnvironmentObject var fanControl: FanController
    @Environment(\.theme) private var theme
    @State private var showAll = false

    private let mainGroups: [SensorGroup] = [.cpuPerformance, .cpuEfficiency, .gpu, .ssd, .battery, .wireless]

    var body: some View {
        SectionedPanel(kind: .sensors) { id in
            switch id {
            case .sensorsGauges: sensorsGaugesSection
            case .sensorsFan: sensorsFanSection
            case .sensorsTemps: sensorsTempsSection
            case .sensorsAll: sensorsAllSection
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var sensorsGaugesSection: some View {
        let s = sampler.sensors
        let fan = s.fans.first
        Card {
            EvenRow {
                tempRing(s.cpuAverage, caption: "CPU")
                tempRing(s.gpuAverage, caption: "GPU")
                if let fan {
                    RingGauge(fraction: fan.fraction, color: theme.fan,
                              value: fan.rpm > 0 ? String(format: "%.0f", fan.rpm) : "OFF",
                              caption: fan.rpm > 0 ? "tr/min" : "Ventilo", size: 80)
                } else {
                    RingGauge(fraction: 0, color: theme.fan, value: "–", caption: "Ventilo", size: 80)
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder private var sensorsFanSection: some View {
        let s = sampler.sensors
        let fan = s.fans.first
        if let fan {
            Card("Ventilateur\(s.fans.count > 1 ? "s" : "")",
                 trailing: fanModeText(fan)) {
                StackedBars(series: [(sampler.fanHistory.values, theme.fan)],
                            maxValue: fan.maxRPM > 0 ? fan.maxRPM : nil, height: 40)
                ForEach(s.fans) { f in
                    VStack(spacing: 4) {
                        LegendRow(color: theme.fan, label: "Ventilateur \(f.id + 1)", value: Fmt.rpm(f.rpm))
                        CapsuleBar(fraction: f.fraction, color: theme.fan)
                        HStack {
                            Text(String(format: "min %.0f", f.minRPM))
                            Spacer()
                            Text(String(format: "cible %.0f", f.targetRPM))
                            Spacer()
                            Text(String(format: "max %.0f", f.maxRPM))
                        }
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var sensorsTempsSection: some View {
        let s = sampler.sensors
        let fan = s.fans.first
        Card("Températures", trailing: "moy. / max") {
            ForEach(mainGroups, id: \.self) { g in
                if let avg = s.average([g]), let mx = s.maximum([g]) {
                    HStack(spacing: 8) {
                        Text(g.rawValue).font(.system(size: 12.5))
                        Spacer()
                        Text(String(format: "%.0f° / %.0f°", avg, mx))
                            .font(.system(size: 12.5).monospacedDigit())
                        RingGauge(fraction: Theme.temperatureFraction(avg), color: theme.temperature(mx),
                                  size: 15, lineWidth: 2.5)
                    }
                }
            }
        }
    }

    @ViewBuilder private var sensorsAllSection: some View {
        let s = sampler.sensors
        let fan = s.fans.first
        Card {
            DisclosureGroup(isExpanded: $showAll) {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(s.temperatures.sorted { $0.celsius > $1.celsius }) { t in
                            HStack {
                                Text(t.key).font(.system(size: 11.5, design: .monospaced))
                                Text(t.group.rawValue).font(.system(size: 11.5)).foregroundStyle(.secondary)
                                Spacer()
                                Text(Fmt.temp(t.celsius)).font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(theme.temperature(t.celsius))
                            }
                        }
                    }
                    .padding(.trailing, 6)
                }
                .frame(height: 170)
            } label: {
                Text("Tous les capteurs SMC (\(s.temperatures.count))")
                    .font(.system(size: 12.5))
            }
        }
    
    }

    private func tempRing(_ c: Double?, caption: String) -> some View {
        RingGauge(fraction: c.map(Theme.temperatureFraction) ?? 0,
                  color: c.map(theme.temperature) ?? theme.track,
                  value: Fmt.temp(c), caption: caption, size: 80)
    }

    /// "mStat · rule" when a fan rule holds the fan, else macOS automatic / manual.
    private func fanModeText(_ fan: FanInfo) -> String {
        if let status = fanControl.fans.first(where: { $0.id == fan.id }), status.manual {
            return "mStat · \(status.ruleName ?? "règle")"
        }
        return fan.manualMode ? "Manuel" : "Automatique"
    }
}
