import Foundation
import MStatLayout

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

    func reading(_ m: Metric?) -> MetricReading {
        guard let m, let r = readings[m] else { return MetricReading(text: "–", fraction: 0, history: [], widestText: "–") }
        return r
    }
}

@MainActor
enum MetricReadings {
    static func context(for kind: MetricKind, elements: [MenuElement], sampler: Sampler) -> RenderContext {
        var readings: [Metric: MetricReading] = [:]
        for m in Set(elements.flatMap(\.metrics)) { readings[m] = read(m, sampler) }
        return RenderContext(kind: kind, perCore: sampler.cpu.perCore,
                             efficiencyCores: sampler.cpu.efficiencyCores, readings: readings)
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
