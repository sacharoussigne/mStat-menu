import MStatLayout
import SwiftUI

/// Rounded sub-panel with an optional accent caption, as in iStat Menus 7.
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String?
    var trailing: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, trailing: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if title != nil || trailing != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title.uppercased())
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.accent)
                    }
                    Spacer()
                    if let trailing {
                        Text(trailing)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.cardFill))
    }
}

struct PanelContainer<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.isPanelPreview) private var isPreview
    var kind: MetricKind? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
            if !isPreview { PanelFooter(kind: kind) }
        }
        .padding(10)
        .frame(width: 320)
        .background(alignment: .top) {
            if let tint = theme.panelTint {
                LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
        }
    }
}

struct PanelFooter: View {
    var kind: MetricKind?
    @EnvironmentObject private var updater: Updater
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Button("Moniteur d'activité") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            Spacer()
            if let update = updater.available {
                Button { openSettings() } label: {
                    Label("Mise à jour \(update.version)", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(theme.accent))
                }
                .help("Voir la mise à jour dans les réglages")
            }
            Button {
                openSettings(kind)
            } label: { Image(systemName: "gearshape") }
                .keyboardShortcut(",", modifiers: .command)
                .help("Réglages (⌘,)")
            Button {
                NSApp.terminate(nil)
            } label: { Image(systemName: "power") }
                .help("Quitter mStat")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
}

extension Notification.Name {
    /// Opens the "What's new" window for the running version.
    static let showWhatsNew = Notification.Name("mstat.showWhatsNew")

    /// Object: the `MetricKind` whose page to show, or nil for the general page.
    static let openSettings = Notification.Name("mstat.openSettings")
}

@MainActor
func openSettings(_ kind: MetricKind? = nil) {
    NotificationCenter.default.post(name: .openSettings, object: kind)
}
