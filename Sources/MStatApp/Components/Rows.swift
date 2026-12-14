import AppKit
import MStatCore
import SwiftUI

/// "● Label        value" row.
struct LegendRow: View {
    var color: Color?
    var label: String
    var value: String
    var valueColor: Color? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let color {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(label).lineLimit(1)
            Spacer(minLength: 6)
            Text(value).monospacedDigit().foregroundStyle(valueColor ?? .primary)
        }
        .font(.system(size: 12.5))
    }
}

/// Horizontal capsule showing a fraction.
struct CapsuleBar: View {
    @Environment(\.theme) private var theme
    var fraction: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.track)
                Capsule().fill(color)
                    .frame(width: max(3, geo.size.width * min(1, max(0, fraction.isFinite ? fraction : 0))))
            }
        }
        .frame(height: 6)
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    private static let generic = NSWorkspace.shared.icon(for: .unixExecutable)

    /// Application icon when the entry belongs to an app, else the running process icon or a generic one.
    static func icon(for process: ProcessUsage) -> NSImage {
        let key = process.appPath ?? "pid:\(process.pid)"
        if let cached = cache[key] { return cached }
        let icon = process.appPath.map { NSWorkspace.shared.icon(forFile: $0) }
            ?? NSRunningApplication(processIdentifier: process.pid)?.icon ?? generic
        if cache.count > 300 { cache.removeAll() }
        cache[key] = icon
        return icon
    }
}

/// Process line: app icon, name, one or more right-aligned value columns.
struct ProcessRow: View {
    var process: ProcessUsage
    var values: [String]

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: AppIcons.icon(for: process))
                .resizable()
                .frame(width: 16, height: 16)
            Text(process.name).lineLimit(1).truncationMode(.tail)
            if process.count > 1 {
                Text("×\(process.count)")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("\(process.count) processus regroupés")
            }
            Spacer(minLength: 6)
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                Text(v).monospacedDigit().frame(minWidth: 52, alignment: .trailing)
            }
        }
        .font(.system(size: 12.5))
    }
}
