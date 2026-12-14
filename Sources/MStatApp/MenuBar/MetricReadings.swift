import AppKit
import MStatLayout
import SwiftUI

/// A metric resolved for the menu bar: short text, 0...1 fraction and 0...1 history.
struct MetricReading {
    var text: String
    var fraction: Double
    var history: [Double]
    /// Widest text this metric can show, so items keep a stable width.
    var widestText: String
}

/// Everything the menu bar renderer needs, read from the sampler once per redraw.
struct RenderContext {
    var kind: MetricKind
    var perCore: [Double]
    var efficiencyCores: Int
    var readings: [Metric: MetricReading]
    /// Outlines and text: black for a template image, else the menu bar's text color.
    var ink: NSColor = .black
    /// Data color per colored element; missing = monochrome (ink).
    var elementColors: [UUID: NSColor] = [:]
    var coresColors: (efficiency: NSColor, performance: NSColor)?

    var isTemplate: Bool { elementColors.isEmpty && coresColors == nil }

    func reading(_ m: Metric?) -> MetricReading {
        guard let m, let r = readings[m] else { return MetricReading(text: "–", fraction: 0, history: [], widestText: "–") }
        return r
    }
}

@MainActor
enum MetricReadings {
    /// - Parameters:
    ///   - ink: menu bar text color; nil = monochrome template rendering (no colors).
    static func context(for kind: MetricKind, elements: [MenuElement], sampler: Sampler,
                        layout: MenuLayout, ink: NSColor?) -> RenderContext {
        var readings: [Metric: MetricReading] = [:]
        for m in Set(elements.flatMap(\.metrics)) { readings[m] = read(m, sampler) }
        var ctx = RenderContext(kind: kind, perCore: sampler.cpu.perCore,
                                efficiencyCores: sampler.cpu.efficiencyCores, readings: readings)
        guard let ink else { return ctx }
        ctx.ink = ink
        let theme = Theme.resolved(layout.themeID, overrides: layout.module(kind).colors)
        for e in elements {
            // Labels stay monochrome in "colored menu bar" mode, like system menu bar text.
            let automatic: ElementColor = layout.isMenuBarColored && e.kind != .label ? .theme : .monochrome
            let mode = e.colorMode == .automatic ? automatic : e.colorMode
            switch mode {
            case .automatic, .monochrome:
                continue
            case let .custom(hex):
                if let c = Color(hex: hex) { ctx.elementColors[e.id] = NSColor(c) }
            case .theme:
                if e.kind == .cores {
                    ctx.coresColors = (NSColor(theme.efficiency), NSColor(theme.performance))
                } else if e.kind == .rates {
                    ctx.elementColors[e.id] = NSColor(theme.read)
                } else if let m = e.metric {
                    // Temperatures follow their level (green / orange / red).
                    let color = m.isTemperature
                        ? sampler.temperatureValue(m).map(Theme.temperatureColor) ?? theme.color(m.colorRole)
                        : theme.color(m.colorRole)
                    ctx.elementColors[e.id] = NSColor(color)
                } else {
                    ctx.elementColors[e.id] = NSColor(theme.accent)
                }
            }
        }
        return ctx
    }

    /// Whether any element would be drawn in color (then the image cannot be a template).
    static func needsColor(_ elements: [MenuElement], layout: MenuLayout) -> Bool {
        elements.contains { e in
            switch e.colorMode {
            case .automatic: layout.isMenuBarColored && e.kind != .label
            case .monochrome: false
            case .theme, .custom: true
            }
        }
    }

    static func read(_ metric: Metric, _ s: Sampler) -> MetricReading {
        switch metric {
        case .cpuTotal: return percent(s.cpu.total, s.cpuHistory.values)
        case .gpuUsage: return percent(s.gpu ?? 0, s.gpuHistory.values)
        case .memUsed: return percent(s.memory.usedFraction, s.memoryHistory.values)
        case .memPressure: return percent(s.memory.pressure, s.pressureHistory.values)
        case .diskUsed:
            let f = s.disk.main?.usedFraction ?? 0
            return percent(f, [])
        case .cpuTemp: return temperature(s.sensors.cpuAverage, s.cpuTempHistory.values)
        case .gpuTemp: return temperature(s.sensors.gpuAverage, [])
        case .fanRPM:
            guard let fan = s.sensors.fans.first else {
                return MetricReading(text: "–", fraction: 0, history: [], widestText: "0000 rpm")
            }
            // Rounded to 50 rpm: the reading jitters by a few rpm every tick, each change costs a redraw.
            let text = fan.rpm > 0 ? String(format: "%.0f rpm", (fan.rpm / 50).rounded() * 50) : "OFF"
            let top = max(fan.maxRPM, 1)
            return MetricReading(text: text, fraction: fan.fraction,
                                 history: s.fanHistory.values.map { $0 / top }, widestText: "0000 rpm")
        case .diskIO:
            let io = zip(s.readHistory.values, s.writeHistory.values).map(+)
            return rate(s.disk.readBytesPerSec + s.disk.writeBytesPerSec, io)
        case .diskRead: return rate(s.disk.readBytesPerSec, s.readHistory.values)
        case .diskWrite: return rate(s.disk.writeBytesPerSec, s.writeHistory.values)
        case .netUp: return rate(s.network.uploadBytesPerSec, s.uploadHistory.values)
        case .netDown: return rate(s.network.downloadBytesPerSec, s.downloadHistory.values)
        }
    }

    private static func clamp(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }

    private static func percent(_ f: Double, _ history: [Double]) -> MetricReading {
        MetricReading(text: String(format: "%.0f%%", clamp(f) * 100), fraction: clamp(f),
                      history: history.map(clamp), widestText: "100%")
    }

    private static func temperature(_ c: Double?, _ history: [Double]) -> MetricReading {
        MetricReading(text: c.map { String(format: "%.0f°", $0) } ?? "–",
                      fraction: c.map(Theme.temperatureFraction) ?? 0,
                      history: history.map(Theme.temperatureFraction), widestText: "100°")
    }

    /// Rates are scaled on the recent peak, with a 1 Ko/s floor so idle noise stays flat.
    private static func rate(_ bps: Double, _ history: [Double]) -> MetricReading {
        let peak = max(history.max() ?? 0, bps, 1_000)
        return MetricReading(text: Fmt.rate(bps), fraction: clamp(bps / peak),
                             history: history.map { clamp($0 / peak) }, widestText: "1000 Ko/s")
    }
}
