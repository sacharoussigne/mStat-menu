import Foundation

/// Index math of a live drag-to-reorder list (rows of equal pitch).
public enum ReorderMath {
    /// Index the dragged row would land on.
    public static func target(from: Int, translation: CGFloat, pitch: CGFloat, count: Int) -> Int {
        min(max(0, from + Int((translation / pitch).rounded())), count - 1)
    }

    /// Vertical shift of the row at `index` while another row is dragged from `from` to `target`.
    public static func shift(index: Int, from: Int, target: Int, pitch: CGFloat) -> CGFloat {
        if from < target, index > from, index <= target { return -pitch }
        if from > target, index >= target, index < from { return pitch }
        return 0
    }

    /// `Array.move(fromOffsets:toOffset:)` destination for moving one item from `from` to final index `to`.
    public static func moveDestination(from: Int, to: Int) -> Int { to > from ? to + 1 : to }
}
