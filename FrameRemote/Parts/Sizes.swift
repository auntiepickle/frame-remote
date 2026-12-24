import CoreGraphics

/// The window without anything taken off: iOS's bars depend on the layout, so a layout that depended on them could swing to and fro. It is
/// measured behind all views, never inside a stack or in a view whose size follows from it.
struct Window: Equatable, Sendable {
    var size: CGSize
    var folds: [Fold] = []

    /// In whole points. A size that trembles by a fraction must not lay everything out again and again.
    var rounded: Window {
        Window(size: CGSize(width: size.width.rounded(), height: size.height.rounded()),
               folds: folds.map { Fold(frame: $0.frame.integral, isActive: $0.isActive) })
    }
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

/// How many tiles or cards stand side by side: the fewest that are not wider than their thumbnails look good.
enum Columns {
    static let gap: CGFloat = 12

    /// Pieces, upright. Never one alone.
    static func tiles(in width: CGFloat, isLargeText: Bool) -> Int { max(2, fewest(width, upTo: isLargeText ? 225 : 150)) }
    /// Galleries, with their name and a button.
    static func cards(in width: CGFloat, isLargeText: Bool) -> Int { fewest(width, upTo: isLargeText ? 430 : 215) }

    private static func fewest(_ width: CGFloat, upTo most: CGFloat) -> Int {
        max(1, Int(((width + gap) / (most + gap)).rounded(.up)))
    }
}
