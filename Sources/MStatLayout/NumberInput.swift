import Foundation

/// Parsing of numbers typed in inline fields ("4 500", "4500 tr/min", "72,5").
public enum NumberInput {
    /// Value clamped to `range` and rounded to `step`, or nil if the text holds no number.
    public static func parse(_ text: String, range: ClosedRange<Double>, step: Double = 1) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".")
            .filter { $0.isNumber || $0 == "." || $0 == "-" }
        guard let value = Double(cleaned), value.isFinite else { return nil }
        let rounded = step > 0 ? (value / step).rounded() * step : value
        return min(max(rounded, range.lowerBound), range.upperBound)
    }
}
