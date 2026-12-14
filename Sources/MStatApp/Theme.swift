import AppKit
import MStatLayout
import SwiftUI

/// Colors and card style shared by panels and colored menu bar elements.
/// Built from a preset (`ThemeID`) plus optional per-module overrides.
struct Theme {
    var accent: Color
    var user: Color
    var system: Color
    var efficiency: Color
    var performance: Color
    var gpu: Color
    var read: Color
    var write: Color
    var app: Color
    var wired: Color
    var compressed: Color
    var cached: Color
    var fan: Color
    /// Tint behind panel cards, nil = plain system material.
    var panelTint: Color?
    var cardFill = Color.primary.opacity(0.06)
    var track = Color.primary.opacity(0.12)

    static let standard = Theme.preset(.system)

    func color(_ role: ColorRole) -> Color {
        switch role {
        case .accent: accent
        case .user: user
        case .system: system
        case .efficiency: efficiency
        case .performance: performance
        case .gpu: gpu
        case .app: app
        case .wired: wired
        case .compressed: compressed
        case .cached: cached
        case .read: read
        case .write: write
        case .fan: fan
        }
    }

    mutating func set(_ role: ColorRole, _ c: Color) {
        switch role {
        case .accent: accent = c
        case .user: user = c
        case .system: system = c
        case .efficiency: efficiency = c
        case .performance: performance = c
        case .gpu: gpu = c
        case .app: app = c
        case .wired: wired = c
        case .compressed: compressed = c
        case .cached: cached = c
        case .read: read = c
        case .write: write = c
        case .fan: fan = c
        }
    }

    /// Preset with the module's overrides applied.
    static func resolved(_ id: ThemeID, overrides: [ColorRole: String]?) -> Theme {
        var t = preset(id)
        for (role, hex) in overrides ?? [:] {
            if let c = Color(hex: hex) { t.set(role, c) }
        }
        return t
    }

    func level(_ fraction: Double) -> Color {
        switch fraction {
        case ..<0.6: Color(hex: "#4DD173")!
        case ..<0.85: Color(hex: "#FF9E33")!
        default: Color(hex: "#FF4D6B")!
        }
    }

    func temperature(_ c: Double) -> Color {
        Self.temperatureColor(c)
    }

    static func temperatureColor(_ c: Double) -> Color {
        switch c {
        case ..<70: Color(hex: "#4DD173")!
        case ..<90: Color(hex: "#FF9E33")!
        default: Color(hex: "#FF4D6B")!
        }
    }

    /// Position of a temperature on the 20–110 °C gauge scale.
    static func temperatureFraction(_ c: Double) -> Double {
        min(1, max(0, (c - 20) / 90))
    }

    // MARK: Presets

    static func preset(_ id: ThemeID) -> Theme {
        func t(_ accent: String, user: String, system: String, e: String, p: String, gpu: String,
               read: String, write: String, app: String, wired: String, compressed: String,
               cached: String = "#8E8E93", fan: String, tint: String?) -> Theme {
            Theme(accent: Color(hex: accent)!, user: Color(hex: user)!, system: Color(hex: system)!,
                  efficiency: Color(hex: e)!, performance: Color(hex: p)!, gpu: Color(hex: gpu)!,
                  read: Color(hex: read)!, write: Color(hex: write)!, app: Color(hex: app)!,
                  wired: Color(hex: wired)!, compressed: Color(hex: compressed)!, cached: Color(hex: cached)!,
                  fan: Color(hex: fan)!, panelTint: tint.flatMap { Color(hex: $0) })
        }
        switch id {
        case .system:
            return t("#4D9EFF", user: "#3D8FFF", system: "#FF4D6B", e: "#F561A8", p: "#3D8FFF", gpu: "#66D9F2",
                     read: "#3D8FFF", write: "#FF4D6B", app: "#3D8FFF", wired: "#FF9E33", compressed: "#F561A8",
                     fan: "#40D9CC", tint: nil)
        case .mono:
            return t("#EBEBEB", user: "#EBEBEB", system: "#8C8C8C", e: "#BFBFBF", p: "#F2F2F2", gpu: "#CCCCCC",
                     read: "#E6E6E6", write: "#8C8C8C", app: "#EBEBEB", wired: "#A6A6A6", compressed: "#737373",
                     cached: "#4D4D4D", fan: "#D9D9D9", tint: "#2B2B2E")
        case .ocean:
            return t("#4FC3F7", user: "#2F80ED", system: "#2EC4B6", e: "#56CCF2", p: "#2F80ED", gpu: "#00E5FF",
                     read: "#2F80ED", write: "#2EC4B6", app: "#2F80ED", wired: "#56CCF2", compressed: "#2EC4B6",
                     fan: "#00E5FF", tint: "#0B3D91")
        case .sunset:
            return t("#FFB347", user: "#FF8C42", system: "#FF3C38", e: "#FFD166", p: "#FF8C42", gpu: "#FFB347",
                     read: "#FF8C42", write: "#FF3C38", app: "#FF8C42", wired: "#FFD166", compressed: "#FF3C38",
                     fan: "#FFD166", tint: "#5A1E0F")
        case .violet:
            return t("#B388FF", user: "#7C4DFF", system: "#FF4FA3", e: "#FF4FA3", p: "#7C4DFF", gpu: "#B388FF",
                     read: "#7C4DFF", write: "#FF4FA3", app: "#7C4DFF", wired: "#B388FF", compressed: "#FF4FA3",
                     fan: "#B388FF", tint: "#3A1C71")
        case .forest:
            return t("#7CD992", user: "#34C759", system: "#A3E635", e: "#A3E635", p: "#34C759", gpu: "#5EEAD4",
                     read: "#34C759", write: "#FACC15", app: "#34C759", wired: "#A3E635", compressed: "#5EEAD4",
                     fan: "#5EEAD4", tint: "#0F3D2E")
        case .rose:
            return t("#FF8FB1", user: "#FF4F8B", system: "#FFB3C7", e: "#FFB3C7", p: "#FF4F8B", gpu: "#FF8FB1",
                     read: "#FF4F8B", write: "#C084FC", app: "#FF4F8B", wired: "#FFB3C7", compressed: "#C084FC",
                     fan: "#FF8FB1", tint: "#5B1236")
        case .neon:
            return t("#00F5D4", user: "#00BBF9", system: "#F15BB5", e: "#F15BB5", p: "#00BBF9", gpu: "#00F5D4",
                     read: "#00BBF9", write: "#F15BB5", app: "#00BBF9", wired: "#FEE440", compressed: "#F15BB5",
                     fan: "#00F5D4", tint: "#10002B")
        }
    }
}

extension Color {
    init?(hex: String) {
        guard let c = Hex.components(hex) else { return nil }
        self.init(red: c.r, green: c.g, blue: c.b)
    }

    /// "#RRGGBB" in sRGB, for storing user-picked colors.
    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return Hex.string(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent)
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
