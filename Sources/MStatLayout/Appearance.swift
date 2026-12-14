import Foundation

/// Named color slots of a theme. A module can override any of them (see `ModuleLayout.colors`).
public enum ColorRole: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case accent, user, system, efficiency, performance, gpu
    case app, wired, compressed, cached
    case read, write
    case fan
}

/// Built-in color themes.
public enum ThemeID: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, mono, ocean, sunset, violet, forest, rose, neon
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "Système"
        case .mono: "Mono"
        case .ocean: "Océan"
        case .sunset: "Crépuscule"
        case .violet: "Violet"
        case .forest: "Forêt"
        case .rose: "Rose"
        case .neon: "Néon"
        }
    }
}

/// Appearance of the detail panels.
public enum PanelAppearance: String, Codable, CaseIterable, Sendable {
    case auto, light, dark

    public var title: String {
        switch self {
        case .auto: "Auto"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }
}

/// How one menu bar element is colored.
public enum ElementColor: Equatable, Sendable {
    /// Follow the global "colored menu bar" switch.
    case automatic
    case monochrome
    case theme
    /// "#RRGGBB"
    case custom(String)

    /// Stored form in `MenuElement.color`.
    public var stored: String? {
        switch self {
        case .automatic: nil
        case .monochrome: "mono"
        case .theme: "theme"
        case let .custom(hex): hex
        }
    }

    public init(stored: String?) {
        switch stored {
        case nil: self = .automatic
        case "mono": self = .monochrome
        case "theme": self = .theme
        case let hex?: self = Hex.isValid(hex) ? .custom(hex) : .automatic
        }
    }
}

public enum Hex {
    /// "#RRGGBB" → components 0...1.
    public static func components(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public static func isValid(_ hex: String) -> Bool { components(hex) != nil }

    public static func string(r: Double, g: Double, b: Double) -> String {
        func c(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

extension Metric {
    /// Theme color used when an element showing this metric is drawn in color.
    public var colorRole: ColorRole {
        switch self {
        case .cpuTotal: .user
        case .cpuTemp, .gpuTemp: .accent
        case .gpuUsage: .gpu
        case .memUsed, .memPressure: .app
        case .diskUsed, .diskIO, .diskRead: .read
        case .diskWrite, .netUp: .write
        case .netDown: .read
        case .fanRPM: .fan
        }
    }

    /// Temperatures are colored by level (green / orange / red) rather than by a fixed role.
    public var isTemperature: Bool { self == .cpuTemp || self == .gpuTemp }
}
