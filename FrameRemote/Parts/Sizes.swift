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

/// Where the wall's picture and its words stand, on Now and on the page beside a list. The picture is as large as it can be, 9:16.
struct WallPose: Equatable, Sendable {
    var picture: CGRect
    /// Title, line of time and actions, and the rows if they stand there. Where they need more height than this, they scroll.
    var words: CGRect
    var isBeside: Bool
    /// On a phone that stands like a laptop: the lower half, for the rows alone.
    var lowerHalf: CGRect? = nil

    /// The rows "Next", "Time on the wall" and "Filter" have room among the words.
    var wordsHoldRows: Bool { lowerHalf == nil && isBeside && words.width >= 296 && words.height >= 500 }

    static let gap: CGFloat = 24
    private static let widestWords: CGFloat = 460
    private static let ratio: CGFloat = 16.0 / 9

    /// `area` is what the bars and the margins leave, and the folds are in the same coordinates. `hasColumn`: the tabs stand at the side,
    /// and the words lie closer to the lower edge.
    static func at(_ area: CGRect, folds: [Fold], isLargeText: Bool, hasColumn: Bool) -> WallPose {
        for fold in folds {
            let place = fold.frame
            if fold.isUpright, place.minX > area.minX, place.maxX < area.maxX { return acrossTheFold(area, place) }
            if !fold.isUpright, fold.isActive, place.minY > area.minY, place.maxY < area.maxY {
                var upper = area, lower = area
                upper.size.height = place.minY - area.minY
                lower.origin.y = place.maxY
                lower.size.height = area.maxY - place.maxY
                var pose = at(upper, folds: [], isLargeText: isLargeText, hasColumn: hasColumn)
                pose.lowerHalf = lower
                return pose
            }
        }
        let below = Self.below(area, isLargeText: isLargeText, hasColumn: hasColumn)
        let isRoomy = area.width >= 660 && area.height >= 460
        guard let beside = Self.beside(area, wordsAtLeast: isRoomy || isLargeText ? 300 : 186) else { return below }
        // A flat window can leave the words next to nothing below.
        return beside.picture.height > below.picture.height * 1.1 || below.words.height < 100 ? beside : below
    }

    private static func below(_ area: CGRect, isLargeText: Bool, hasColumn: Bool) -> WallPose {
        let need: CGFloat = hasColumn ? 155 : 180
        // Large letters need the room more than the picture does.
        let wanted = isLargeText ? 160 : max(140, (area.height - need) / ratio)
        let width = max(0, min(wanted, area.width, area.height / ratio))
        let height = width * ratio
        let words = isLargeText ? area.height - height : min(area.height - height, need)
        let top = area.minY + (area.height - height - words) / 2
        let wide = min(widestWords, area.width)
        return WallPose(picture: CGRect(x: area.midX - width / 2, y: top, width: width, height: height),
                        words: CGRect(x: area.midX - wide / 2, y: top + height, width: wide, height: words), isBeside: false)
    }

    /// One group in the middle. nil: too narrow for both.
    private static func beside(_ area: CGRect, wordsAtLeast least: CGFloat) -> WallPose? {
        let width = min(area.width - gap - least, area.height / ratio)
        guard width >= 140 else { return nil }
        let wide = min(widestWords, area.width - gap - width), height = width * ratio
        let left = area.midX - (width + gap + wide) / 2
        return WallPose(picture: CGRect(x: left, y: area.midY - height / 2, width: width, height: height),
                        words: CGRect(x: left + width + gap, y: area.minY, width: wide, height: area.height), isBeside: true)
    }

    /// Each on its own half of a phone that opens like a book, bent or not.
    private static func acrossTheFold(_ area: CGRect, _ fold: CGRect) -> WallPose {
        let half = fold.minX - area.minX
        let width = min(half, area.height / ratio), height = width * ratio
        return WallPose(picture: CGRect(x: area.minX + (half - width) / 2, y: area.midY - height / 2, width: width, height: height),
                        words: CGRect(x: fold.maxX, y: area.minY, width: min(widestWords, area.maxX - fold.maxX), height: area.height),
                        isBeside: true)
    }
}
