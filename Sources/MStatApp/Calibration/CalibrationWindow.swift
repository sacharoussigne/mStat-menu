import AppKit
import MStatCore
import MStatLayout
import SwiftUI

/// Opens the calibration assistant in its own window.
@MainActor
final class CalibrationWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show<V: View>(_ content: V) {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingController(rootView: content)
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(white: 0.075, alpha: 1)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.setContentSize(NSSize(width: 680, height: 640))
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            window?.contentViewController = nil
            window = nil
        }
    }
}

extension Notification.Name {
    static let openCalibration = Notification.Name("mstat.openCalibration")
}

struct CalibrationView: View {
    var accent: Color
    @EnvironmentObject private var runner: CalibrationRunner
    @EnvironmentObject private var store: CalibrationStore
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(showHistory ? "Historique" : "Étalonnage des ventilateurs").font(.system(size: 26, weight: .bold))
                    Text("Bruit et température mesurés sur ton Mac pour une courbe sur mesure.")
                        .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if !runner.isRunning, !store.history.records.isEmpty {
                    Button(showHistory ? "Retour" : "Historique (\(store.history.records.count))") { showHistory.toggle() }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(.top, 30)

            ScrollView(showsIndicators: false) {
                Group {
                    if showHistory {
                        HistoryView(accent: accent)
                    } else {
                        switch runner.state {
                        case .idle: IntroView(accent: accent)
                        case let .running(phase): RunView(phase: phase, accent: accent)
                        case let .finished(record): ResultView(record: record, accent: accent)
                        case let .failed(message): FailedView(message: message, accent: accent)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 26)
        .frame(width: 680, height: 640)
        .background(
            ZStack {
                Color(white: 0.075)
                RadialGradient(colors: [accent.opacity(0.28), .clear], center: .topLeading, startRadius: 10, endRadius: 520)
            }
        )
        .environment(\.colorScheme, .dark)
        .tint(accent)
    }
}

// MARK: - Intro

private struct IntroView: View {
    var accent: Color
    @EnvironmentObject private var runner: CalibrationRunner
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var sampler: Sampler
    @State private var target: CalibrationTarget = .balanced
    @State private var includeGPU = false
    @State private var micAllowed = AudioLevelMeter.hasPermission

    private var cpuCalm: Bool {
        let recent = sampler.cpuHistory.values.suffix(5)
        return !recent.isEmpty && recent.reduce(0, +) / Double(recent.count) < 0.15
    }

    var body: some View {
        let ready = fans.service == .ready && PowerState.isOnACPower && cpuCalm && !sampler.sensors.fans.isEmpty
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "Avant de commencer", accent: accent) {
                check("Service des ventilateurs installé", ok: fans.service == .ready,
                      detail: "Réglages › Ventilateurs › Installer")
                check("Mac branché sur secteur", ok: PowerState.isOnACPower, detail: "La charge complète vide vite la batterie")
                check("Micro autorisé", ok: micAllowed, detail: "Demandé au lancement ; seuls des niveaux sont gardés, rien n'est enregistré")
                check("CPU au calme", ok: cpuCalm,
                      detail: String(format: "Actuellement %.0f %% · ferme les apps gourmandes", sampler.cpu.total * 100))
                check("Pièce silencieuse, Mac posé à plat", ok: nil, detail: "Ne pas utiliser le Mac pendant la mesure ; il sera bruyant par moments")
            }

            SettingsCard(title: "Objectif", accent: accent) {
                settingRow("Température max sous pleine charge",
                           detail: "Plus haut = plus silencieux, plus bas = plus frais") {
                    PillPicker(selection: $target,
                               options: CalibrationTarget.allCases.map { ($0, "\($0.title) \(Int($0.celsius))°") },
                               accent: accent)
                }
                settingRow("Tester aussi le GPU", detail: "Utile pour le jeu, la 3D, l'IA locale ; double la durée") {
                    Toggle("", isOn: $includeGPU).toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
                }
            }

            HStack {
                Label("Durée estimée : ~\(CalibrationRunner.estimatedMinutes(gpu: includeGPU)) min", systemImage: "clock")
                    .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.65))
                Spacer()
                Button("Lancer l'étalonnage") { runner.start(target: target, includeGPU: includeGPU) }
                    .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                    .disabled(!ready)
                    .opacity(ready ? 1 : 0.5)
            }
        }
        .task {
            if !micAllowed { micAllowed = AudioLevelMeter.hasPermission }
        }
    }

    private func check(_ label: String, ok: Bool?, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok == nil ? "info.circle.fill" : ok! ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok == nil ? accent : ok! ? Color(hex: "#4DD173")! : Color(hex: "#FF4D6B")!)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(SettingsStyle.row))
    }
}

// MARK: - Running

private struct RunView: View {
    let phase: CalibrationRunner.Phase
    var accent: Color
    @EnvironmentObject private var runner: CalibrationRunner

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "Mesure en cours", accent: accent) {
                Text(phase.title).font(.system(size: 15, weight: .semibold))
                ProgressView(value: runner.progress).tint(accent)
                HStack {
                    Text("\(Int(runner.progress * 100)) %")
                    Spacer()
                    Text("Reste environ \(Int((runner.remaining / 60).rounded(.up))) min")
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
            }
            HStack(spacing: 14) {
                metric("Bruit", runner.liveNoise.map { String(format: "+%.1f dB", $0) } ?? "référence…", trace: runner.noiseTrace,
                       maxValue: 25)
                metric("Ventilateur", String(format: "%.0f tr/min", runner.liveRPM), trace: [], maxValue: nil)
                metric("CPU", runner.liveTemp.map { String(format: "%.0f °C", $0) } ?? "–", trace: runner.tempTrace, maxValue: 105)
            }
            Text("Ne touche pas au Mac et garde la pièce calme. Tu peux arrêter à tout moment : la charge s'arrête et le ventilateur est rendu à macOS.")
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
            HStack {
                Spacer()
                Button("Arrêter") { runner.stop() }
                    .buttonStyle(SoftButtonStyle(tint: Color(hex: "#FF4D5E")!, prominent: true))
            }
        }
    }

    private func metric(_ title: String, _ value: String, trace: [Double], maxValue: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(0.5).foregroundStyle(accent)
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
            StackedBars(series: [(trace, accent)], maxValue: maxValue, capacity: 120, height: 36)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(SettingsStyle.card))
    }
}

// MARK: - Result

private struct ResultView: View {
    let record: CalibrationRecord
    var accent: Color
    @EnvironmentObject private var runner: CalibrationRunner
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var store: CalibrationStore
    @State private var applied = false

    var body: some View {
        let rule = CalibrationAnalysis.generateRule(record)
        let quiet = CalibrationAnalysis.inaudibleRPM(record.noise, fanMin: record.fanMin)
        let needed = record.thermal[.cpu].flatMap { CalibrationAnalysis.neededRPM($0, target: record.target.celsius) }
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "Résultat", accent: accent) {
                fact("speaker.slash.fill", "Inaudible jusqu'à \(Int(quiet)) tr/min")
                if let needed {
                    fact("thermometer.medium", "\(Int(record.target.celsius)) °C tenus à pleine charge CPU avec \(Int(needed)) tr/min")
                } else {
                    fact("exclamationmark.triangle.fill", "Même au maximum, le CPU dépasse \(Int(record.target.celsius)) °C : la règle accélère tôt")
                }
                if let wear = store.wear(of: record) { WearRow(report: wear, accent: accent) }
            }
            HStack(alignment: .top, spacing: 14) {
                SettingsCard(title: "Bruit selon la vitesse", accent: accent) {
                    LineChart(points: record.noise.map { ($0.rpm, $0.decibels) }, yLabel: "dB", accent: accent, marker: nil)
                        .frame(height: 130)
                }
                SettingsCard(title: "Température atteinte", accent: accent) {
                    LineChart(points: (record.thermal[.cpu] ?? []).map { ($0.rpm, $0.celsius) }, yLabel: "°C", accent: accent,
                              marker: record.target.celsius,
                              second: (record.thermal[.gpu] ?? []).map { ($0.rpm, $0.celsius) })
                        .frame(height: 130)
                }
            }
            SettingsCard(title: "Règle proposée · \(rule.name)", accent: accent) {
                CurvePreview(rule: rule, current: nil, minRPM: record.fanMin, maxRPM: record.fanMax, accent: accent)
                    .frame(height: 110)
                Text(rule.sortedTiers.map { "\(Int($0.celsius)) °C → \(Int($0.rpm)) tr/min" }.joined(separator: "  ·  "))
                    .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
            HStack {
                Button("Nouvel étalonnage") { runner.reset() }.buttonStyle(SoftButtonStyle())
                Spacer()
                if applied {
                    Label("Règle appliquée", systemImage: "checkmark.circle.fill").foregroundStyle(accent)
                } else {
                    Button("Garder seulement le résultat") { runner.reset() }.buttonStyle(SoftButtonStyle())
                    Button("Appliquer comme règle") {
                        fans.update { s in
                            s.rules.removeAll { $0.name.hasPrefix("Étalonné") }
                            s.rules.append(rule)
                            s.enabled = true
                        }
                        applied = true
                    }
                    .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                }
            }
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 13))
    }
}

private struct FailedView: View {
    let message: String
    var accent: Color
    @EnvironmentObject private var runner: CalibrationRunner

    var body: some View {
        SettingsCard(title: "Étalonnage interrompu", accent: accent) {
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13))
            Text("Le ventilateur a été rendu à macOS et tes règles sont de nouveau actives.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            Button("Recommencer") { runner.reset() }.buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
        }
    }
}

// MARK: - History

private struct HistoryView: View {
    var accent: Color
    @EnvironmentObject private var store: CalibrationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Le premier étalonnage sert de référence. Si le Mac chauffe de plus en plus à vitesse égale, la poussière ou la pâte thermique sont en cause.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            ForEach(store.history.records.reversed()) { r in
                SettingsCard(accent: accent) {
                    HStack {
                        Text(r.date.formatted(date: .long, time: .shortened)).font(.system(size: 14, weight: .semibold))
                        if r.id == store.history.reference?.id {
                            Text("référence").font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(accent.opacity(0.3)))
                        }
                        Spacer()
                        Button { store.remove(r.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5))
                    }
                    Text([r.ambientCelsius.map { String(format: "Air ambiant %.0f °C", $0) },
                          "Objectif \(r.target.title) \(Int(r.target.celsius)) °C",
                          r.thermal[.gpu] != nil ? "CPU + GPU" : "CPU"].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    if let wear = store.wear(of: r) { WearRow(report: wear, accent: accent) }
                }
            }
        }
    }
}

private struct WearRow: View {
    let report: CalibrationAnalysis.WearReport
    var accent: Color

    var body: some View {
        let (text, color): (String, Color) = switch report.level {
        case .good: ("Refroidissement comme au premier étalonnage", Color(hex: "#4DD173")!)
        case .watch: ("Refroidissement un peu moins efficace : à surveiller", Color(hex: "#FF9E33")!)
        case .clean: ("Refroidissement nettement moins efficace : nettoyage conseillé", Color(hex: "#FF4D6B")!)
        }
        VStack(alignment: .leading, spacing: 3) {
            Label(text, systemImage: report.level == .good ? "checkmark.seal.fill" : "wrench.and.screwdriver.fill")
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(color)
            Text([String(format: "Écart à l'air ambiant %@%.0f %%", report.riseIncrease >= 0 ? "+" : "", report.riseIncrease * 100),
                  report.extraRPM.map { String(format: "%@%.0f %% de tr/min pour la même température", $0 >= 0 ? "+" : "", $0 * 100) }]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55))
        }
    }
}

/// Small line chart: speed on x, value on y, optional horizontal target line.
private struct LineChart: View {
    let points: [(Double, Double)]
    let yLabel: String
    var accent: Color
    let marker: Double?
    var second: [(Double, Double)] = []

    var body: some View {
        Canvas { ctx, size in
            let all = points + second
            guard let minX = all.map(\.0).min(), let maxX = all.map(\.0).max() else { return }
            let ys = all.map(\.1) + (marker.map { [$0] } ?? [])
            let lo = (ys.min() ?? 0) - 2, hi = (ys.max() ?? 1) + 2
            func p(_ v: (Double, Double)) -> CGPoint {
                CGPoint(x: CGFloat((v.0 - minX) / max(maxX - minX, 1)) * (size.width - 8) + 4,
                        y: size.height - 14 - CGFloat((v.1 - lo) / max(hi - lo, 0.1)) * (size.height - 24))
            }
            if let m = marker {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: p((minX, m)).y))
                line.addLine(to: CGPoint(x: size.width, y: p((minX, m)).y))
                ctx.stroke(line, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                ctx.draw(Text("objectif \(Int(m))\(yLabel)").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)),
                         at: CGPoint(x: size.width - 44, y: p((minX, m)).y - 7))
            }
            for (series, color) in [(points, accent), (second, Color.orange)] where !series.isEmpty {
                let sorted = series.sorted { $0.0 < $1.0 }
                var path = Path()
                path.move(to: p(sorted[0]))
                for v in sorted.dropFirst() { path.addLine(to: p(v)) }
                ctx.stroke(path, with: .color(color), lineWidth: 2)
                for v in sorted {
                    ctx.fill(Path(ellipseIn: CGRect(x: p(v).x - 3, y: p(v).y - 3, width: 6, height: 6)), with: .color(color))
                }
            }
            ctx.draw(Text("\(Int(minX)) tr/min").font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)),
                     at: CGPoint(x: 30, y: size.height - 5))
            ctx.draw(Text("\(Int(maxX))").font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)),
                     at: CGPoint(x: size.width - 16, y: size.height - 5))
        }
    }
}
