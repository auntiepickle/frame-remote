import SwiftUI

/// From left to right, each as wide as its word, and on in the next row.
struct PieceChips: Layout {
    var gap: CGFloat = 6

    /// Where each one begins, and what all of them need.
    static func places(_ sizes: [CGSize], in width: CGFloat, gap: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var left: CGFloat = 0, top: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for size in sizes {
            if left > 0, left + size.width > width {
                left = 0
                top += height + gap
                height = 0
            }
            points.append(CGPoint(x: left, y: top))
            widest = max(widest, left + size.width)
            height = max(height, size.height)
            left += size.width + gap
        }
        return (points: points, size: CGSize(width: widest, height: top + height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return PieceChips.places(sizes(subviews, width), in: width, gap: gap).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = self.sizes(subviews, bounds.width)
        for (index, point) in PieceChips.places(sizes, in: bounds.width, gap: gap).points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(sizes[index]))
        }
    }

    /// A word that is too long for a whole row gets no more than that.
    private func sizes(_ subviews: Subviews, _ width: CGFloat) -> [CGSize] {
        subviews.map { subview in
            let own = subview.sizeThatFits(.unspecified)
            return own.width <= width ? own : subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }
}
