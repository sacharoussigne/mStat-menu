import SwiftUI

/// Colors and card style shared by all panels. One default theme for now;
/// later the user will pick among several (accent variants).
struct Theme {
    var accent = Color(red: 0.30, green: 0.62, blue: 1.00)
    var user = Color(red: 0.24, green: 0.56, blue: 1.00)
    var system = Color(red: 1.00, green: 0.30, blue: 0.42)
    var efficiency = Color(red: 0.96, green: 0.38, blue: 0.66)
    var performance = Color(red: 0.24, green: 0.56, blue: 1.00)
    var gpu = Color(red: 0.40, green: 0.85, blue: 0.95)
    var read = Color(red: 0.24, green: 0.56, blue: 1.00)
    var write = Color(red: 1.00, green: 0.30, blue: 0.42)
    var app = Color(red: 0.24, green: 0.56, blue: 1.00)
    var wired = Color(red: 1.00, green: 0.62, blue: 0.20)
    var compressed = Color(red: 0.96, green: 0.38, blue: 0.66)
    var cached = Color.gray
    var fan = Color(red: 0.25, green: 0.85, blue: 0.80)
    var cardFill = Color.primary.opacity(0.06)
    var track = Color.primary.opacity(0.12)

    static let standard = Theme()

    func level(_ fraction: Double) -> Color {
        switch fraction {
        case ..<0.6: Color(red: 0.30, green: 0.82, blue: 0.45)
        case ..<0.85: Color(red: 1.00, green: 0.62, blue: 0.20)
        default: Color(red: 1.00, green: 0.30, blue: 0.42)
        }
    }

    func temperature(_ c: Double) -> Color {
        switch c {
        case ..<70: Color(red: 0.30, green: 0.82, blue: 0.45)
        case ..<90: Color(red: 1.00, green: 0.62, blue: 0.20)
        default: Color(red: 1.00, green: 0.30, blue: 0.42)
        }
    }

    /// Position of a temperature on the 20–110 °C gauge scale.
    static func temperatureFraction(_ c: Double) -> Double {
        min(1, max(0, (c - 20) / 90))
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.standard
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
