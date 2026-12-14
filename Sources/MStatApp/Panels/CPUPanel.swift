import SwiftUI

struct CPUPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme

    var body: some View {
        let cpu = sampler.cpu
        let s = sampler.sensors
        PanelContainer {
            Card("CPU", trailing: [Fmt.temp(s.cpuAverage), String(format: "charge %.2f", cpu.loadAverage.0)]
                .joined(separator: " · ")) {
                StackedBars(series: [(sampler.cpuUserHistory.values, theme.user),
                                     (sampler.cpuSystemHistory.values, theme.system)],
                            maxValue: 1, height: 70)
                HStack(spacing: 14) {
                    LegendRow(color: theme.user, label: "Utilisateur", value: Fmt.percent(cpu.user))
                    LegendRow(color: theme.system, label: "Système", value: Fmt.percent(cpu.system))
                }
            }

            Card {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(Array(cpu.perCore.enumerated()), id: \.offset) { i, usage in
                        RingGauge(fraction: usage,
                                  color: cpu.isEfficiencyCore(i) ? theme.efficiency : theme.performance,
                                  size: 30, lineWidth: 4)
                            .help(String(format: "%@ %d : %.0f %%",
                                         cpu.isEfficiencyCore(i) ? "Cœur E" : "Cœur P",
                                         cpu.isEfficiencyCore(i) ? i + 1 : i - cpu.efficiencyCores + 1,
                                         usage * 100))
                    }
                }
                LegendRow(color: theme.efficiency, label: "Cœurs efficacité (\(cpu.efficiencyCores))",
                          value: Fmt.percent(cpu.efficiencyUsage))
                LegendRow(color: theme.performance, label: "Cœurs performance (\(cpu.performanceCores))",
                          value: Fmt.percent(cpu.performanceUsage))
            }

            Card("GPU", trailing: sampler.gpu.map(Fmt.percent)) {
                HStack {
                    RingGauge(fraction: sampler.gpu ?? 0, color: theme.gpu,
                              value: Fmt.percentNumber(sampler.gpu ?? 0), unit: "%", caption: "GPU", size: 62)
                    Spacer()
                    tempRing(s.gpuAverage, caption: "Temp GPU")
                    Spacer()
                    tempRing(s.cpuAverage, caption: "Temp CPU")
                    Spacer()
                    tempRing(s.cpuMax, caption: "CPU max")
                }
            }

            Card("Processus", trailing: "CPU") {
                if sampler.topCPU.isEmpty {
                    Text("Mesure en cours…").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(sampler.topCPU) { p in
                    ProcessRow(process: p, values: [String(format: "%.1f %%", p.cpu * 100)])
                }
            }
        }
    }

    private func tempRing(_ c: Double?, caption: String) -> some View {
        RingGauge(fraction: c.map(Theme.temperatureFraction) ?? 0,
                  color: c.map(theme.temperature) ?? theme.track,
                  value: Fmt.temp(c), caption: caption, size: 62)
    }
}
