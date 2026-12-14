import Foundation
import SwiftUI   // Array.move(fromOffsets:toOffset:)
import Testing
@testable import MStatLayout

@Suite struct ReorderMathTests {
    @Test func targetFollowsTranslation() {
        #expect(ReorderMath.target(from: 1, translation: 0, pitch: 44, count: 4) == 1)
        #expect(ReorderMath.target(from: 1, translation: 30, pitch: 44, count: 4) == 2)   // past half a row
        #expect(ReorderMath.target(from: 1, translation: 20, pitch: 44, count: 4) == 1)
        #expect(ReorderMath.target(from: 0, translation: 500, pitch: 44, count: 4) == 3)  // clamped
        #expect(ReorderMath.target(from: 2, translation: -500, pitch: 44, count: 4) == 0)
    }

    @Test func othersMakeRoom() {
        // Dragging row 0 down to 2: rows 1 and 2 move up, row 3 stays.
        #expect(ReorderMath.shift(index: 1, from: 0, target: 2, pitch: 44) == -44)
        #expect(ReorderMath.shift(index: 2, from: 0, target: 2, pitch: 44) == -44)
        #expect(ReorderMath.shift(index: 3, from: 0, target: 2, pitch: 44) == 0)
        // Dragging row 3 up to 1: rows 1 and 2 move down.
        #expect(ReorderMath.shift(index: 1, from: 3, target: 1, pitch: 44) == 44)
        #expect(ReorderMath.shift(index: 0, from: 3, target: 1, pitch: 44) == 0)
    }

    @Test func moveDestinationMatchesArrayMove() {
        var a = ["A", "B", "C", "D"]
        a.move(fromOffsets: IndexSet(integer: 0), toOffset: ReorderMath.moveDestination(from: 0, to: 2))
        #expect(a == ["B", "C", "A", "D"])
        var b = ["A", "B", "C", "D"]
        b.move(fromOffsets: IndexSet(integer: 3), toOffset: ReorderMath.moveDestination(from: 3, to: 1))
        #expect(b == ["A", "D", "B", "C"])
    }
}
