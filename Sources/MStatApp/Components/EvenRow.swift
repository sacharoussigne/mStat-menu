import SwiftUI

/// Lays children out in equal-width columns, each one centered: even gaps whatever the item count.
struct EvenRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = sizes.map(\.height).max() ?? 0
        let width = proposal.width ?? sizes.map(\.width).reduce(0, +)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let column = bounds.width / CGFloat(subviews.count)
        for (i, subview) in subviews.enumerated() {
            let center = CGPoint(x: bounds.minX + column * (CGFloat(i) + 0.5), y: bounds.midY)
            subview.place(at: center, anchor: .center, proposal: .unspecified)
        }
    }
}
