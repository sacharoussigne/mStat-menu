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
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
            PanelFooter()
        }
        .padding(10)
        .frame(width: 320)
        .environment(\.theme, .standard)
    }
}

struct PanelFooter: View {
    var body: some View {
        HStack(spacing: 12) {
            Button("Moniteur d'activité") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            Spacer()
            Button {
                NotificationCenter.default.post(name: .openSettings, object: nil)
            } label: { Image(systemName: "gearshape") }
                .help("Réglages")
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
    static let openSettings = Notification.Name("mstat.openSettings")
}
