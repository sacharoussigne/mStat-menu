import Foundation

/// How a metric is drawn in the menu bar. Fixed defaults for now; a per-item setting comes later.
enum MenuBarStyle: String, CaseIterable {
    case text    // caption over value
    case bar     // caption over a capsule bar
    case graph   // vertical caption + mini history graph
    case rates   // "↑ upload" over "↓ download"

    static func current(for kind: MetricKind) -> MenuBarStyle {
        switch kind {
        case .cpu: .graph
        case .memory, .disk: .bar
        case .sensors: .text
        case .network: .rates
        }
    }
}

/// Everything a renderer needs to draw one menu bar item.
struct MenuBarContent {
    var caption: String
    var value: String
    var fraction: Double
    var history: [Double]   // values in 0...1
}
