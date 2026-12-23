import CoreGraphics

/// The window without anything taken off: iOS's bars depend on the layout, so a layout that depended on them could swing to and fro.
struct Window: Equatable, Sendable {
    var size: CGSize
    var folds: [Fold] = []
}

/// Whether a list and what was chosen in it stand in the window together. The borders are places in the window.
enum Pages: Equatable, Sendable {
    case one
    /// The list ends at the first number, the other page begins at the second.
    case beside(CGFloat, CGFloat)
    /// The phone stands like a laptop: the other page ends at the first number, and the list begins below the second.
    case stacked(CGFloat, CGFloat)

    var areTwo: Bool { self != .one }

    static func at(_ window: Window, isLargeText: Bool) -> Pages {
        let width = window.size.width, height = window.size.height
        for fold in window.folds {
            let place = fold.frame
            if fold.isUpright, place.minX > 0, place.maxX < width { return .beside(place.minX, place.maxX) }
            if !fold.isUpright, fold.isActive, place.minY > 0, place.maxY < height { return .stacked(place.minY, place.maxY) }
        }
        guard width >= (isLargeText ? 1000 : 820), height >= 600 else { return .one }
        let middle = min(600, (width / 2).rounded())
        return .beside(middle, middle)
    }
}
