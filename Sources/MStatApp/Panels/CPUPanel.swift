import MStatLayout
import SwiftUI

struct CPUPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme

    var body: some View {
        SectionedPanel(kind: .cpu) { id in
            switch id {
            case .cpuGraph: cpuGraphSection
            case .cpuCores: cpuCoresSection
            case .cpuGPU: cpuGPUSection
            case .cpuProcesses: cpuProcessesSection
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var cpuGraphSection: some View {
        let cpu = sampler.cpu
        let s = sampler.sensors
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
    }

    @ViewBuilder private var cpuCoresSection: some View {
        let cpu = sampler.cpu
        let s = sampler.sensors
        Card {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 10) {
                ForEach(Array(cpu.perCore.enumerated()), id: \.offset) { i, usage in
                    RingGauge(fraction: usage,
                              color: cpu.isEfficiencyCore(i) ? theme.efficiency : theme.performance,
                              size: 40, lineWidth: 5)
                        .help(String(format: "%@ %d : %.0f %%",
                                     cpu.isEfficiencyCore(i) ? "Cœur E" : "Cœur P",
                                     cpu.isEfficiencyCore(i) ? i + 1 : i - cpu.efficiencyCores + 1,
                                     usage * 100))
                }
            }
            .padding(.vertical, 2)
            LegendRow(color: theme.efficiency, label: "Cœurs efficacité (\(cpu.efficiencyCores))",
                      value: Fmt.percent(cpu.efficiencyUsage))
            LegendRow(color: theme.performance, label: "Cœurs performance (\(cpu.performanceCores))",
                      value: Fmt.percent(cpu.performanceUsage))
        }
    }

    @ViewBuilder private var cpuGPUSection: some View {
        let cpu = sampler.cpu
        let s = sampler.sensors
        Card("GPU", trailing: sampler.gpu.map(Fmt.percent)) {
            EvenRow {
                RingGauge(fraction: sampler.gpu ?? 0, color: theme.gpu,
                          value: Fmt.percentNumber(sampler.gpu ?? 0), unit: "%", caption: "Util.", size: 60)
                tempRing(s.gpuAverage, caption: "GPU")
                tempRing(s.cpuAverage, caption: "CPU")
                tempRing(s.cpuMax, caption: "CPU max")
            }
        }
    }

    @ViewBuilder private var cpuProcessesSection: some View {
        let cpu = sampler.cpu
        let s = sampler.sensors
        Card("Processus", trailing: "CPU") {
            if sampler.topCPU.isEmpty {
                Text("Mesure en cours…").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sampler.topCPU) { p in
                ProcessRow(process: p, values: [String(format: "%.1f %%", p.cpu * 100)])
            }
        }
    
    }

    private func tempRing(_ c: Double?, caption: String) -> some View {
        RingGauge(fraction: c.map(Theme.temperatureFraction) ?? 0,
                  color: c.map(theme.temperature) ?? theme.track,
                  value: Fmt.temp(c), caption: caption, size: 60)
    }
}
