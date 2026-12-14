import SwiftUI

struct CPUPanel: View {
    @EnvironmentObject var sampler: Sampler

    var body: some View {
        let cpu = sampler.cpu
        PanelContainer {
            PanelHeader(title: "CPU", value: Fmt.percent(cpu.total))
            Sparkline(values: sampler.cpuHistory.values, maxValue: 1, color: .blue)
            InfoRow(label: "Utilisateur", value: Fmt.percent(cpu.user), color: .blue)
            InfoRow(label: "Système", value: Fmt.percent(cpu.system), color: .red)
            InfoRow(label: "Inactif", value: Fmt.percent(max(0, 1 - cpu.total)))
            InfoRow(label: "Charge moyenne",
                    value: String(format: "%.2f  %.2f  %.2f", cpu.loadAverage.0, cpu.loadAverage.1, cpu.loadAverage.2))
            if let t = sampler.sensors.cpuAverage {
                InfoRow(label: "Température", value: Fmt.temp(t), color: tempColor(t))
            }

            SectionTitle("Cœurs (\(cpu.performanceCores) P + \(cpu.efficiencyCores) E)")
            // Apple Silicon numbers efficiency cores first, then performance cores.
            ForEach(Array(cpu.perCore.enumerated()), id: \.offset) { i, usage in
                HStack(spacing: 6) {
                    Text(i < cpu.efficiencyCores ? "E\(i + 1)" : "P\(i - cpu.efficiencyCores + 1)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 22, alignment: .leading)
                    UsageBar(fraction: usage)
                    Text(Fmt.percent(usage))
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
            }

            SectionTitle("Processus")
            if sampler.topCPU.isEmpty {
                Text("Mesure en cours…").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sampler.topCPU) { p in
                InfoRow(label: p.name, value: String(format: "%.1f %%", p.cpu * 100))
            }
        }
    }
}
