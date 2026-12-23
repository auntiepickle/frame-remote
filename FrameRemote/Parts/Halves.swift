import SwiftUI

/// The wall's picture, its words, and the rows that a phone standing like a laptop shows in its lower half: three views at most, in this
/// order. The first two are the same views in every form, so a clip plays on when the window changes. See `WallPose`.
struct Halves: Layout {
    var folds: [Fold] = []
    var isLargeText = false
    var hasColumn = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let pose = WallPose.at(CGRect(origin: .zero, size: bounds.size), folds: folds, isLargeText: isLargeText, hasColumn: hasColumn)
        for (view, place) in zip(subviews, [pose.picture, pose.words, pose.lowerHalf ?? .zero]) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }
}
