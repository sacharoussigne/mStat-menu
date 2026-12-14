import AppKit
import Charts
import SwiftUI

enum Fmt {
    static func percent(_ f: Double) -> String { String(format: "%.0f %%", f * 100) }

    static func bytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .memory)
    }

    static func diskBytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .file)
    }

    static func rate(_ bps: Double) -> String {
        // Int64(Double) traps on NaN or overflow: clamp to a sane range first.
        let safe = bps.isFinite ? min(max(0, bps), 1e15) : 0
        return ByteCountFormatter.string(fromByteCount: Int64(safe), countStyle: .file) + "/s"
    }

    static func temp(_ c: Double?) -> String { c.map { String(format: "%.0f °C", $0) } ?? "–" }

    static func rpm(_ r: Double) -> String { String(format: "%.0f tr/min", r) }
}

/// Color from green to red depending on load or temperature level.
func levelColor(_ fraction: Double) -> Color {
    switch fraction {
    case ..<0.6: .green
    case ..<0.85: .orange
    default: .red
    }
}

func tempColor(_ c: Double) -> Color {
    switch c {
    case ..<70: .green
    case ..<90: .orange
    default: .red
    }
}

struct PanelHeader: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            Text(value).font(.title2.monospacedDigit().weight(.semibold))
        }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var color: Color? = nil
    var font: Font = .callout

    var body: some View {
        HStack {
            if let color {
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(font)
    }
}

struct UsageBar: View {
    let fraction: Double
    var color: Color? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color ?? levelColor(fraction))
                    .frame(width: max(2, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 6)
    }
}

/// Area chart of recent values. `maxValue` nil means auto-scale.
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double? = nil
    var minValue: Double = 0
    var color: Color = .accentColor

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { item in
            AreaMark(x: .value("t", item.offset), yStart: .value("min", minValue), yEnd: .value("v", item.element))
                .foregroundStyle(color.opacity(0.25))
                .interpolationMethod(.monotone)
            LineMark(x: .value("t", item.offset), y: .value("v", item.element))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: 0...max(1, 89))
        .chartYScale(domain: minValue...max(minValue + 1, maxValue ?? ((values.max() ?? 1) * 1.15)))
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quinary))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct PanelFooter: View {
    var body: some View {
        HStack {
            Button("Moniteur d'activité") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            Spacer()
            Button {
                NotificationCenter.default.post(name: .openSettings, object: nil)
            } label: { Image(systemName: "gearshape") }
                .help("Réglages")
            Button {
                NSApp.terminate(nil)
            } label: { Image(systemName: "power") }
                .help("Quitter mStat")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.top, 4)
    }
}

struct PanelContainer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
            Divider()
            PanelFooter()
        }
        .padding(14)
        .frame(width: 300)
    }
}

extension Notification.Name {
    static let openSettings = Notification.Name("mstat.openSettings")
}
