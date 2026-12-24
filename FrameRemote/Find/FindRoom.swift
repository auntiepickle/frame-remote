import SwiftUI

/// The parts of the window that can be used, taken from the wall's places.
struct FindRoom {
    let form: WallPlaces.Form
    /// Without the column, from the upper edge to the lower one.
    let content: CGRect
    /// Below the clock.
    let top: CGFloat
    /// Where the wall's row ends.
    let foot: CGFloat
    let picture: CGRect
    /// The width of words and buttons, in the middle of an upright window or beside the picture.
    private let left: CGFloat
    private let width: CGFloat
    private let fold: Fold?

    init(_ space: WallSpace) {
        let wall = WallPlaces.at(space, .whole)
        let content = wall.content, isBeside = wall.form == .beside
        let row = isBeside ? wall.row : wall.row.insetBy(dx: 16, dy: 0)
        let width = min(400, row.width)
        form = wall.form
        self.content = content
        picture = wall.wall
        foot = wall.row.maxY
        top = max(isBeside ? 16 : 20, space.safe.top, content.minY > 0 ? content.minY + 20 : 0)
        self.width = width
        left = isBeside ? row.minX : (row.midX - width / 2).rounded()
        fold = space.folds.first { one in
            if one.isUpright { return isBeside && one.frame.minX > content.minX && one.frame.maxX < content.maxX }
            return one.isActive && one.frame.minY > content.minY && one.frame.maxY < content.maxY
        }
    }

    var isFolded: Bool { fold != nil }

    /// An upright window, but on a large screen no higher than looks well together.
    func calm(_ most: CGFloat) -> CGRect {
        let height = min(most, foot - top)
        return CGRect(x: left, y: (top + (foot - top - height) / 2).rounded(), width: width, height: height)
    }

    /// Beside the picture, or below it on a phone that is bent like a laptop.
    var beside: CGRect {
        let first = form == .above ? (fold?.frame.maxY ?? top) + 12 : top
        return CGRect(x: left, y: first, width: width, height: foot - first)
    }

    /// The upper half of such a phone.
    var above: CGRect { CGRect(x: left, y: top, width: width, height: (fold?.frame.minY ?? foot) - 12 - top) }

    /// Two columns of one width, on both sides of a fold if there is one.
    var halves: (CGRect, CGRect) {
        let height = foot - top
        if let fold {
            func half(_ from: CGFloat, _ to: CGFloat) -> CGRect {
                let width = min(340, to - from - 48)
                return CGRect(x: ((from + to - width) / 2).rounded(), y: top, width: width, height: height)
            }
            return (half(content.minX, fold.frame.minX), half(fold.frame.maxX, content.maxX))
        }
        let whole = min(728, content.width - 40), gap: CGFloat = whole >= 600 ? 48 : 24
        let width = ((whole - gap) / 2).rounded(.down), left = (content.midX - whole / 2).rounded()
        return (CGRect(x: left, y: top, width: width, height: height), CGRect(x: left + width + gap, y: top, width: width, height: height))
    }
}
