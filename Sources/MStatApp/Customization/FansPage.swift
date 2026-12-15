import MStatCore
import MStatLayout
import SwiftUI

/// Settings › Ventilateurs: helper service, live fan state and the rules editor.
struct FansPage: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var sampler: Sampler

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Toggle("", isOn: Binding(get: { fans.settings.enabled }, set: { on in fans.update { $0.enabled = on } }))
                        .toggleStyle(PillToggleStyle(accent: accent, large: true))
                        .fixedSize()
                        .disabled(fans.service != .ready && !fans.settings.enabled)
                    PageHeader(title: "Ventilateurs",
                               subtitle: "Accélère les ventilateurs selon les capteurs de ton choix. macOS garde la main sous les paliers.") {
                        EmptyView()
                    }
                }
                .padding(.top, 36)

                ServiceCard(accent: accent)
                SafetyCard(accent: accent)
                StatusCard(accent: accent)
                CalibrationCard(accent: accent)
                RulesSection(accent: accent)
                    .opacity(fans.settings.enabled ? 1 : 0.55)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
        .onAppear { Task { await fans.refreshService() } }
    }
}

// MARK: - Service

private struct ServiceCard: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController

    var body: some View {
        SettingsCard(title: "Service système", accent: accent) {
            settingRow(title, detail: detail) {
                switch fans.service {
                case .checking, .working:
                    ProgressView().controlSize(.small)
                case .notInstalled:
                    Button("Installer") { Task { await fans.installService() } }
                        .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                case .outdated, .unreachable, .failed:
                    HStack {
                        Button("Réinstaller") { Task { await fans.installService() } }
                            .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                        if HelperInstaller.isInstalled {
                            Button("Désinstaller") { Task { await fans.uninstallService() } }.buttonStyle(SoftButtonStyle())
                        }
                    }
                case .ready:
                    Button("Désinstaller") { Task { await fans.uninstallService() } }.buttonStyle(SoftButtonStyle())
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Label("Piloter un ventilateur demande les droits administrateur : un petit service est installé une fois (mot de passe demandé).",
                      systemImage: "lock.shield")
                Label("Sécurité : si mStat se ferme ou ne répond plus 10 s, le service rend la main à macOS. Au-delà de \(Int(fans.settings.emergencyCelsius)) °C sur le CPU, ventilateur au maximum.",
                      systemImage: "checkmark.shield")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    private var title: String {
        switch fans.service {
        case .notInstalled: "Non installé"
        case .checking: "Vérification…"
        case .ready: "Installé et actif"
        case .outdated: "Mise à jour du service nécessaire"
        case .unreachable: "Installé mais injoignable"
        case let .working(text): text
        case .failed: "Échec"
        }
    }

    private var detail: String? {
        switch fans.service {
        case .unreachable: "Réinstalle-le (signature de mStat changée ?)."
        case let .failed(message): message
        case .outdated: "Le service ne correspond plus à cette version de mStat."
        default: nil
        }
    }
}

// MARK: - Safety

/// "Never below macOS" switch, on by default; turning it off asks for confirmation.
private struct SafetyCard: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @State private var confirmDisable = false

    private static let warning = Color(hex: "#FF9E33")!

    var body: some View {
        let keepsFloor = fans.settings.keepsMacOSFloor
        SettingsCard(title: "Sécurité", accent: accent) {
            settingRow("Ne jamais descendre sous la vitesse de macOS",
                       detail: "Si macOS veut un ventilateur plus rapide que ta règle, c'est macOS qui l'emporte.") {
                Toggle("", isOn: Binding(get: { keepsFloor }, set: { on in
                    if on { fans.update { $0.respectMacOSFloor = nil } } else { confirmDisable = true }
                }))
                .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
            }
            if !keepsFloor {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Self.warning)
                    Text("Désactivé : tes règles imposent leur vitesse, même plus basse que celle de macOS. Un réglage trop bas peut faire chauffer ton Mac et réduire ses performances. Le seuil d'urgence (\(Int(fans.settings.emergencyCelsius)) °C → vitesse max) reste actif.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Self.warning.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Self.warning.opacity(0.45)))
            }
        }
        .alert("Ignorer la vitesse choisie par macOS ?", isPresented: $confirmDisable) {
            Button("Annuler", role: .cancel) {}
            Button("Ignorer macOS", role: .destructive) { fans.update { $0.respectMacOSFloor = false } }
        } message: {
            Text("Tes règles pourront faire tourner les ventilateurs moins vite que macOS ne le ferait. Si elles sont trop basses, ton Mac peut chauffer davantage et ralentir pour se protéger. Sous le premier palier d'une règle, macOS garde la main, et au-delà de \(Int(fans.settings.emergencyCelsius)) °C le ventilateur passe au maximum.")
        }
    }
}

// MARK: - Calibration

private struct CalibrationCard: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var calibrations: CalibrationStore

    var body: some View {
        SettingsCard(title: "Étalonnage", accent: accent) {
            settingRow("Courbe sur mesure", detail: summary) {
                Button("Lancer l'étalonnage…") { NotificationCenter.default.post(name: .openCalibration, object: nil) }
                    .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                    .disabled(fans.service != .ready)
            }
            Text("mStat écoute la pièce, fait chauffer la puce et essaie plusieurs vitesses pour trouver la courbe la plus silencieuse qui tient ta température cible. Relancé plus tard, il indique si le Mac a besoin d'un nettoyage.")
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var summary: String {
        guard let last = calibrations.history.latest else { return "Aucun étalonnage pour l'instant (~25 min)" }
        var text = "Dernier : \(last.date.formatted(date: .abbreviated, time: .omitted))"
        if let wear = calibrations.wear(of: last) {
            let suffix = switch wear.level {
            case .good: " · refroidissement OK"
            case .watch: " · à surveiller"
            case .clean: " · nettoyage conseillé"
            }
            text += suffix
        }
        return text
    }
}

// MARK: - Live status

private struct StatusCard: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var sampler: Sampler

    var body: some View {
        let list = fans.fans.isEmpty ? sampler.sensors.fans.map {
            FanController.FanStatus(id: $0.id, rpm: $0.rpm, minRPM: $0.minRPM, maxRPM: $0.maxRPM,
                                    manual: false, target: nil, ruleName: nil, emergency: false)
        } : fans.fans
        SettingsCard(title: "État", accent: accent) {
            if list.isEmpty {
                Text("Aucun ventilateur détecté sur ce Mac.").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
            }
            ForEach(list) { f in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "fan.fill").foregroundStyle(f.manual ? accent : .white.opacity(0.6))
                        Text("Ventilateur \(f.id + 1)").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(String(format: "%.0f tr/min", f.rpm)).font(.system(size: 13).monospacedDigit())
                    }
                    CapsuleBar(fraction: (f.rpm - f.minRPM) / max(f.maxRPM - f.minRPM, 1), color: accent)
                    Text(f.manual
                         ? "mStat · \(f.ruleName ?? "règle") · cible \(Int(f.target ?? 0)) tr/min"
                         : "Automatique (macOS) · \(Int(f.minRPM))–\(Int(f.maxRPM)) tr/min")
                        .font(.system(size: 11.5))
                        .foregroundStyle(f.emergency ? .red : .white.opacity(0.55))
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(SettingsStyle.row))
            }
        }
        .environment(\.theme, Theme.standard)
    }
}

// MARK: - Rules

private struct RulesSection: View {
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var sampler: Sampler

    private var fanMax: Double { sampler.sensors.fans.first?.maxRPM ?? 6000 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RÈGLES").font(.system(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(accent)
                Spacer()
                Menu {
                    ForEach(FanRule.presets(maxRPM: fanMax), id: \.name) { preset in
                        Button(preset.name) { fans.update { $0.rules.append(preset.rule.fresh()) } }
                    }
                } label: {
                    Label("Ajouter une règle", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if fans.settings.rules.isEmpty {
                SettingsCard(accent: accent) {
                    Text("Aucune règle. Ajoute une règle prédéfinie puis ajuste ses paliers. Le ventilateur suit la règle la plus exigeante.")
                        .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
                }
            }
            ForEach(fans.settings.rules) { rule in
                RuleCard(rule: rule, accent: accent)
            }
        }
    }
}

private extension FanRule {
    func fresh() -> FanRule {
        var r = self
        r.id = UUID()
        return r
    }
}

private struct RuleCard: View {
    let rule: FanRule
    var accent: Color
    @EnvironmentObject private var fans: FanController
    @EnvironmentObject private var sampler: Sampler

    private func edit(_ change: @escaping (inout FanRule) -> Void) {
        fans.update { s in
            if let i = s.rules.firstIndex(where: { $0.id == rule.id }) { change(&s.rules[i]) }
        }
    }

    private var fan: FanInfo? {
        sampler.sensors.fans.first { $0.id == (rule.fan ?? 0) } ?? sampler.sensors.fans.first
    }

    var body: some View {
        let snap = sampler.sensors
        let current = fans.temperature(rule.source, in: snap)
        let minRPM = fan?.minRPM ?? 1000, maxRPM = fan?.maxRPM ?? 6000
        SettingsCard(accent: accent) {
            HStack(spacing: 10) {
                TextField("Nom", text: Binding(get: { rule.name }, set: { v in edit { $0.name = v } }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Toggle("", isOn: Binding(get: { rule.enabled }, set: { v in edit { $0.enabled = v } }))
                    .toggleStyle(PillToggleStyle(accent: accent)).fixedSize()
                Button { fans.update { $0.rules.removeAll { $0.id == rule.id } } } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.5))
                .help("Supprimer la règle")
            }

            settingRow("Capteur", detail: current.map { String(format: "Actuellement %.0f °C", $0) } ?? "Pas de mesure") {
                SensorPicker(source: Binding(get: { rule.source }, set: { v in edit { $0.source = v } }), snapshot: snap)
            }
            if snap.fans.count > 1 {
                settingRow("Ventilateur", detail: nil) {
                    Picker("", selection: Binding(get: { rule.fan }, set: { v in edit { $0.fan = v } })) {
                        Text("Tous").tag(Int?.none)
                        ForEach(snap.fans) { f in Text("Ventilateur \(f.id + 1)").tag(Int?.some(f.id)) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            settingRow("Entre les paliers", detail: rule.smooth ? "La vitesse varie en continu." : "La vitesse saute d'un palier à l'autre.") {
                PillPicker(selection: Binding(get: { rule.smooth }, set: { v in edit { $0.smooth = v } }),
                           options: [(false, "Paliers"), (true, "Progressif")], accent: accent)
            }

            CurvePreview(rule: rule, current: current, minRPM: minRPM, maxRPM: maxRPM, accent: accent)
                .frame(height: 110)

            VStack(spacing: 6) {
                ForEach(Array(rule.sortedTiers.enumerated()), id: \.offset) { index, tier in
                    TierRow(tier: tier, minRPM: minRPM, maxRPM: maxRPM, accent: accent,
                            canRemove: rule.tiers.count > 1) { newTier in
                        edit { r in
                            var tiers = r.sortedTiers
                            if let new = newTier { tiers[index] = new } else { tiers.remove(at: index) }
                            r.tiers = tiers
                        }
                    }
                }
                Button {
                    edit { r in
                        let last = r.sortedTiers.last ?? FanTier(60, minRPM)
                        r.tiers.append(FanTier(min(last.celsius + 10, 105), min(last.rpm + 1000, maxRPM)))
                    }
                } label: { Label("Ajouter un palier", systemImage: "plus.circle") }
                    .buttonStyle(SoftButtonStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .opacity(rule.enabled ? 1 : 0.6)
    }
}

/// Sensor choice: logical groups first (with live temperature), then every SMC sensor.
private struct SensorPicker: View {
    @Binding var source: SensorSource
    let snapshot: SensorsSnapshot

    private static let groups: [SensorGroup] = [.cpuPerformance, .cpuEfficiency, .gpu, .ssd, .battery, .wireless]

    var body: some View {
        Picker("", selection: $source) {
            Section("Global") {
                Text("CPU global (moyenne)\(temp(snapshot.cpuAverage))").tag(SensorSource.cpuAverage)
                Text("CPU global (max)\(temp(snapshot.cpuMax))").tag(SensorSource.cpuMax)
                Text("GPU global (moyenne)\(temp(snapshot.gpuAverage))").tag(SensorSource.gpuAverage)
            }
            Section("Par groupe (capteur le plus chaud)") {
                ForEach(Self.groups, id: \.id) { g in
                    Text("\(g.rawValue) (max)\(temp(snapshot.maximum([g])))").tag(SensorSource.group(g.id))
                }
            }
            Section("Tous les capteurs") {
                ForEach(snapshot.temperatures.sorted { ($0.group.rawValue, $0.key) < ($1.group.rawValue, $1.key) }) { t in
                    Text("\(t.key) · \(t.group.rawValue)\(temp(t.celsius))").tag(SensorSource.key(t.key))
                }
            }
        }
        .labelsHidden()
        .frame(maxWidth: 300)
    }

    private func temp(_ c: Double?) -> String { c.map { String(format: " — %.0f °C", $0) } ?? "" }
}

private struct TierRow: View {
    let tier: FanTier
    let minRPM: Double
    let maxRPM: Double
    var accent: Color
    let canRemove: Bool
    /// nil = remove.
    let change: (FanTier?) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("Si ≥").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            Stepper(value: Binding(get: { tier.celsius }, set: { change(FanTier($0, tier.rpm)) }), in: 30...105, step: 1) {
                InlineNumber(value: tier.celsius, display: String(format: "%.0f °C", tier.celsius), range: 30...105,
                             accent: accent) { change(FanTier($0, tier.rpm)) }
                    .frame(width: 56, alignment: .trailing)
            }
            .fixedSize()
            Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            Slider(value: Binding(get: { min(max(tier.rpm, minRPM), maxRPM) },
                                  set: { change(FanTier(tier.celsius, ($0 / 50).rounded() * 50)) }),
                   in: minRPM...max(maxRPM, minRPM + 1))
                .tint(accent)
            InlineNumber(value: tier.rpm, display: tier.rpm >= maxRPM ? "Max" : String(format: "%.0f tr/min", tier.rpm),
                         range: minRPM...max(maxRPM, minRPM + 1), step: 10,
                         font: .system(size: 12.5).monospacedDigit(), accent: accent) { change(FanTier(tier.celsius, $0)) }
                .frame(width: 84, alignment: .trailing)
            Button { change(nil) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(canRemove ? 0.55 : 0.15))
                .disabled(!canRemove)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 9).fill(SettingsStyle.row))
    }
}

/// Temperature → rpm curve of a rule, with the current temperature marked.
struct CurvePreview: View {
    let rule: FanRule
    let current: Double?
    let minRPM: Double
    let maxRPM: Double
    var accent: Color

    private let tMin = 30.0, tMax = 105.0

    var body: some View {
        Canvas { ctx, size in
            func x(_ c: Double) -> CGFloat { CGFloat((c - tMin) / (tMax - tMin)) * size.width }
            func y(_ rpm: Double) -> CGFloat {
                size.height - CGFloat((rpm - minRPM) / max(maxRPM - minRPM, 1)) * (size.height - 8) - 4
            }
            // Grid every 10 °C.
            for c in stride(from: 40.0, through: 100, by: 10) {
                var p = Path()
                p.move(to: CGPoint(x: x(c), y: 0))
                p.addLine(to: CGPoint(x: x(c), y: size.height))
                ctx.stroke(p, with: .color(.white.opacity(0.06)), lineWidth: 1)
                ctx.draw(Text("\(Int(c))°").font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.35)),
                         at: CGPoint(x: x(c), y: size.height - 6))
            }
            let tiers = rule.sortedTiers
            guard let first = tiers.first else { return }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y(minRPM)))
            path.addLine(to: CGPoint(x: x(first.celsius), y: y(minRPM)))
            if rule.smooth {
                for t in tiers { path.addLine(to: CGPoint(x: x(t.celsius), y: y(t.rpm))) }
            } else {
                var lastRPM = minRPM
                for t in tiers {
                    path.addLine(to: CGPoint(x: x(t.celsius), y: y(lastRPM)))
                    path.addLine(to: CGPoint(x: x(t.celsius), y: y(t.rpm)))
                    lastRPM = t.rpm
                }
            }
            path.addLine(to: CGPoint(x: size.width, y: y(tiers.last!.rpm)))
            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(accent.opacity(0.15)))
            ctx.stroke(path, with: .color(accent), lineWidth: 2)
            for t in tiers {
                ctx.fill(Path(ellipseIn: CGRect(x: x(t.celsius) - 3, y: y(t.rpm) - 3, width: 6, height: 6)),
                         with: .color(accent))
            }
            if let c = current, c >= tMin, c <= tMax {
                var marker = Path()
                marker.move(to: CGPoint(x: x(c), y: 0))
                marker.addLine(to: CGPoint(x: x(c), y: size.height))
                ctx.stroke(marker, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ctx.draw(Text(String(format: "%.0f°", c)).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white),
                         at: CGPoint(x: x(c), y: 8))
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.25)))
    }
}
