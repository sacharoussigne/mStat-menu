import SwiftUI

/// Visual building blocks of the settings window (dark, iStat-like look).
enum SettingsStyle {
    static let sidebar = Color(white: 0.11)
    static let background = Color(white: 0.075)
    static let card = Color.white.opacity(0.05)
    static let cardStroke = Color.white.opacity(0.08)
    static let row = Color.white.opacity(0.06)
}

/// Rounded translucent card with an accent caption.
struct SettingsCard<Content: View>: View {
    var title: String?
    var accent: Color
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil {
                HStack {
                    if let title {
                        Text(title.uppercased())
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(accent)
                    }
                    Spacer()
                    trailing
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SettingsStyle.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(SettingsStyle.cardStroke))
    }
}

/// Large capsule switch with a check mark, as in the module header.
struct PillToggleStyle: ToggleStyle {
    var accent: Color
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        let w: CGFloat = large ? 54 : 38, h: CGFloat = large ? 30 : 22
        HStack(spacing: 10) {
            configuration.label
            Spacer(minLength: 0)
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? accent : Color.white.opacity(0.18))
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .padding(2.5)
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: h * 0.36, weight: .heavy))
                                .foregroundStyle(accent)
                        }
                    }
            }
            .frame(width: w, height: h)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isOn)
            .onTapGesture { configuration.isOn.toggle() }
        }
        .contentShape(Rectangle())
    }
}

/// Segmented control drawn as a capsule with a sliding selection.
struct PillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    var options: [(Value, String)]
    var accent: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, title) = options[i]
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .frame(minWidth: 44)
                    .foregroundStyle(selection == value ? .white : .white.opacity(0.65))
                    .background(Capsule().fill(selection == value ? accent : .clear))
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selection = value } }
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

/// Plain button with a soft capsule background.
struct SoftButtonStyle: ButtonStyle {
    var tint: Color = .white
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(prominent ? .white : tint)
            .background(Capsule().fill(prominent ? tint : Color.white.opacity(configuration.isPressed ? 0.16 : 0.09)))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Hides interactive chrome (footer buttons) when a panel is shown as a preview in settings.
private struct PanelPreviewKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isPanelPreview: Bool {
        get { self[PanelPreviewKey.self] }
        set { self[PanelPreviewKey.self] = newValue }
    }
}
