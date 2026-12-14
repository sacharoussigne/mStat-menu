import MStatLayout
import SwiftUI

/// State of an in-progress vertical reorder drag.
struct ReorderDrag<ID: Hashable> {
    var id: ID?
    var from = 0
    var target = 0
    var translation: CGFloat = 0
}

/// Live drag-to-reorder for rows of equal height in a vertical stack: the dragged row follows the
/// pointer, the others make room with an animation, and the move is committed on release.
struct ReorderableRow<ID: Hashable>: ViewModifier {
    let id: ID
    let index: Int
    let count: Int
    /// Row height + spacing.
    let pitch: CGFloat
    @Binding var drag: ReorderDrag<ID>
    /// Called on release with the original and final index.
    let onMove: (_ from: Int, _ to: Int) -> Void

    func body(content: Content) -> some View {
        let isDragged = drag.id == id
        let y: CGFloat = isDragged
            ? drag.translation
            : (drag.id == nil ? 0 : ReorderMath.shift(index: index, from: drag.from, target: drag.target, pitch: pitch))
        content
            .scaleEffect(isDragged ? 1.03 : 1)
            .shadow(color: .black.opacity(isDragged ? 0.45 : 0), radius: 12, y: 5)
            .offset(y: y)
            .zIndex(isDragged ? 1 : 0)
            .animation(isDragged ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: drag.target)
            // Global space: the row moves under the pointer, local coordinates would feed back.
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        if drag.id == nil { drag = ReorderDrag(id: id, from: index, target: index) }
                        guard drag.id == id else { return }
                        drag.translation = value.translation.height
                        drag.target = ReorderMath.target(from: index, translation: value.translation.height,
                                                         pitch: pitch, count: count)
                    }
                    .onEnded { _ in
                        guard drag.id == id else { return }
                        let from = drag.from, to = drag.target
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            if from != to { onMove(from, to) }
                            drag = ReorderDrag()
                        }
                    }
            )
    }
}

extension View {
    func reorderable<ID: Hashable>(id: ID, index: Int, count: Int, pitch: CGFloat,
                                   drag: Binding<ReorderDrag<ID>>,
                                   onMove: @escaping (_ from: Int, _ to: Int) -> Void) -> some View {
        modifier(ReorderableRow(id: id, index: index, count: count, pitch: pitch, drag: drag, onMove: onMove))
    }
}

