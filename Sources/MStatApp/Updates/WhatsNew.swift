import AppKit
import MStatCore
import SwiftUI

/// "What's new" window, shown once after an update (like Valkyrie): the notes of the installed
/// version, saved by the updater before relaunching, or read from its GitHub release.
@MainActor
final class WhatsNewController: NSObject, NSWindowDelegate {
    static let seenKey = "whatsNew.seenVersion"
    static let pendingKey = "whatsNew.pending"
    private static let repo = "sacharoussigne/mStat-menu"

    private var window: NSWindow?
    private let accent: () -> Color

    init(accent: @escaping () -> Color) {
        self.accent = accent
    }

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Called at launch: records the running version and shows its notes if it is an upgrade.
    func showIfUpdated() {
        let defaults = UserDefaults.standard
        let seen = defaults.string(forKey: Self.seenKey)
        defaults.set(currentVersion, forKey: Self.seenKey)
        guard ReleaseNotes.shouldShow(current: currentVersion, seen: seen) else { return }
        let version = currentVersion
        Task {
            // Leave the menu bar items time to appear first.
            try? await Task.sleep(for: .seconds(1.5))
            if let notes = await notes(for: version) { show(version: version, notes: notes) }
        }
    }

    /// From settings: notes of the running version.
    func showCurrent() {
        let version = currentVersion
        Task {
            let notes = await notes(for: version)
            show(version: version, notes: notes ?? "Notes indisponibles (hors ligne ?).")
        }
    }

    /// Notes stored by the updater for this version, else the body of its GitHub release.
    private func notes(for version: String) async -> String? {
        let defaults = UserDefaults.standard
        if let pending = defaults.dictionary(forKey: Self.pendingKey),
           pending["version"] as? String == version, let notes = pending["notes"] as? String {
            defaults.removeObject(forKey: Self.pendingKey)
            return notes
        }
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/tags/v\(version)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty
        else { return nil }
        return body
    }

    private func show(version: String, notes: String) {
        window?.close()
        let view = WhatsNewView(version: version, blocks: ReleaseNotes.parse(notes), accent: accent()) { [weak self] in
            self?.window?.close()
        }
        let host = NSHostingController(rootView: view)
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(white: 0.09, alpha: 1)
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.delegate = self
        // Size to the content before centering, else the window grows from a point off center.
        w.setContentSize(host.view.fittingSize)
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            window?.contentViewController = nil
            window = nil
        }
    }
}

private struct WhatsNewView: View {
    let version: String
    let blocks: [ReleaseNotes.Block]
    let accent: Color
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [accent, accent.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("mStat \(version)").font(.system(size: 20, weight: .bold))
                    Text("Nouveautés de cette version").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case let .heading(text):
                            Text(text.uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.6)
                                .foregroundStyle(accent)
                                .padding(.top, 6)
                        case let .bullet(text):
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(accent).frame(width: 5, height: 5).offset(y: -2)
                                Text(inline(text)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            }
                        case let .paragraph(text):
                            Text(inline(text))
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .frame(maxHeight: 360)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))

            HStack {
                Button("Voir sur GitHub") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/sacharoussigne/mStat-menu/releases/tag/v\(version)")!)
                }
                .buttonStyle(SoftButtonStyle())
                Spacer()
                Button("Compris", action: close)
                    .buttonStyle(SoftButtonStyle(tint: accent, prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 30)
        .padding(.bottom, 20)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RadialGradient(colors: [accent.opacity(0.25), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
        )
        .environment(\.colorScheme, .dark)
    }

    /// Inline Markdown (bold, code, links) inside a line.
    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
