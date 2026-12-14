import Foundation

enum Fmt {
    static func percent(_ f: Double) -> String { String(format: "%.0f %%", safe(f) * 100) }

    /// Number only, for big gauges where the unit is drawn smaller.
    static func percentNumber(_ f: Double) -> String { String(format: "%.0f", safe(f) * 100) }

    static func bytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .memory)
    }

    static func diskBytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .file)
    }

    static func rate(_ bps: Double) -> String {
        let (value, unit) = rateParts(bps)
        return "\(value) \(unit)"
    }

    /// Rate split in number and unit, e.g. ("8,8", "Mo/s").
    static func rateParts(_ bps: Double) -> (String, String) {
        let v = safe(bps)
        let units = ["o/s", "Ko/s", "Mo/s", "Go/s"]
        var value = v, i = 0
        while value >= 1000, i < units.count - 1 { value /= 1000; i += 1 }
        let text = value < 10 && i > 0 ? String(format: "%.1f", value) : String(format: "%.0f", value)
        return (text.replacingOccurrences(of: ".", with: ","), units[i])
    }

    static func temp(_ c: Double?) -> String { c.map { String(format: "%.0f°", $0) } ?? "–" }

    static func rpm(_ r: Double) -> String { String(format: "%.0f tr/min", r) }

    /// Int64 and %f conversions trap or print garbage on NaN / infinity.
    private static func safe(_ v: Double) -> Double {
        v.isFinite ? min(max(0, v), 1e15) : 0
    }
}
