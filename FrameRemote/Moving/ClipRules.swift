import CoreGraphics
import Foundation

/// Whether anything may move now, and what may be fetched for it.
struct ClipRules: Equatable {
    /// The app is in front, and nothing covers all of it.
    var isInFront = false
    /// "Reduce Motion".
    var isReduced = false
    /// "Auto-Play Animated Images".
    var playsImages = true
    var isLowPower = false
    /// The phone is so warm that iOS asks for less.
    var isHot = false
    /// The frame answers.
    var canAsk = false
    /// Mobile data, or Low Data Mode.
    var sparesData = false

    var mayPlay: Bool { isInFront && !isReduced && playsImages && !isLowPower && !isHot }

    /// `isOpened`: somebody has opened this very piece.
    func mayFetch(isOpened: Bool) -> Bool { canAsk && (isOpened || !sparesData) }
}

/// How many clips play at once, and how much of each is drawn ahead.
///
/// One picture of 135 by 240 dots takes about half a millisecond to draw, and a clip has about twelve a second: twenty of them take an
/// eighth of one processor. But how fast a phone is, and what else it does, shows only there: so it begins with a few, and goes on by
/// what each picture has really cost.
enum ClipLimits {
    /// Before anything has been measured: what a small phone shows.
    static let first = 6
    static let least = 2
    /// Of one processor, for all clips together.
    static let share = 0.25
    /// For the pictures drawn ahead of all clips.
    static let memory = 16_000_000

    /// An unfolded Duo shows about twenty tiles. A phone with fewer processors has a small screen, too.
    static func ceiling(processors: Int) -> Int { processors >= 6 ? 20 : 8 }

    /// `cost`: in seconds, of one picture. `rate`: pictures a second of one clip.
    static func most(cost: Double?, rate: Double, ceiling: Int) -> Int {
        guard let cost, cost > 0, rate > 0 else { return min(first, ceiling) }
        return Int(max(Double(least), min(Double(ceiling), share / (cost * rate))))
    }

    /// Four pictures are a third of a second: longer than anything holds up the drawing. `bytes`: of one.
    static func ahead(bytes: Int, playing: Int) -> Int {
        max(1, min(4, memory / max(1, bytes * max(1, playing))))
    }
}

/// How a list runs, from how far its tiles have come between two looks.
struct ClipMotion {
    private(set) var isFast = false
    private var still = 0.0

    /// Points a second.
    private static let fast = 900.0, slow = 30.0
    private static let rest = 0.25

    var isAtRest: Bool { still >= ClipMotion.rest }

    mutating func saw(_ points: CGFloat, in seconds: Double) {
        guard seconds > 0 else { return }
        let speed = Double(points) / seconds
        isFast = speed > ClipMotion.fast
        still = speed < ClipMotion.slow ? still + min(seconds, ClipMotion.rest) : 0
    }
}

/// Which of the tiles play: those that are in sight, the ones nearest to the middle first.
enum ClipChoice {
    struct Place {
        var id: Int
        var rect: CGRect
        /// Somebody has opened this very piece.
        var isOpened = false
    }

    /// A third of it is to be seen, or it fills a third of the window.
    static func isInSight(_ rect: CGRect, _ window: CGRect) -> Bool {
        let seen = rect.intersection(window)
        guard !seen.isNull, rect.width > 0, rect.height > 0 else { return false }
        let area = seen.width * seen.height
        return area >= rect.width * rect.height / 3 || area >= window.width * window.height / 3
    }

    static func order(_ places: [Place], in window: CGRect) -> [Int] {
        func distance(_ place: Place) -> CGFloat {
            hypot(place.rect.midX - window.midX, place.rect.midY - window.midY)
        }
        return places.filter { isInSight($0.rect, window) }.sorted { one, other in
            if one.isOpened != other.isOpened { return one.isOpened }
            let near = distance(one), far = distance(other)
            return near == far ? one.id < other.id : near < far
        }.map { $0.id }
    }
}
