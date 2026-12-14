import Foundation

/// Byte sizes with French units (o, Ko, Mo, Go, To) and a decimal comma, like the rates.
public enum ByteFormat {
    /// - Parameter binary: memory sizes use 1024 steps, disk sizes 1000 (as macOS does).
    public static func string(_ bytes: UInt64, binary: Bool) -> String {
        let base: Double = binary ? 1024 : 1000
        let units = ["o", "Ko", "Mo", "Go", "To"]
        var value = Double(bytes), i = 0
        while value >= base, i < units.count - 1 { value /= base; i += 1 }
        let text = i == 0 ? String(format: "%.0f", value) : String(format: "%.2f", value)
        return text.replacingOccurrences(of: ".", with: ",") + " " + units[i]
    }
}
