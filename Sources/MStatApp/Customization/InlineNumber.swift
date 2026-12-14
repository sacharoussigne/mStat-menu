import MStatLayout
import SwiftUI

/// A value shown as text; double-click turns it into a field. Return or clicking elsewhere
/// commits, Escape cancels. The typed value is clamped to `range` and rounded to `step`.
struct InlineNumber: View {
    let value: Double
    let display: String
    let range: ClosedRange<Double>
    var step: Double = 1
    var font: Font = .system(size: 13, weight: .semibold).monospacedDigit()
    var accent: Color
    let commit: (Double) -> Void

    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if editing {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(font)
                    .focused($focused)
                    .onSubmit(finish)
                    .onExitCommand { editing = false }
                    .onChange(of: focused) { _, isFocused in if !isFocused && editing { finish() } }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(accent, lineWidth: 1.2))
                    .onAppear {
                        text = String(format: "%.0f", value)
                        DispatchQueue.main.async { focused = true }
                    }
            } else {
                Text(display)
                    .font(font)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { editing = true }
                    .help("Double-clic pour saisir une valeur")
            }
        }
    }

    private func finish() {
        if let v = NumberInput.parse(text, range: range, step: step), v != value { commit(v) }
        editing = false
    }
}
