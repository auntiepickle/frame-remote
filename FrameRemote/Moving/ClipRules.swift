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

/// How many clips play at once, and what of each is held.
///
/// A clip is drawn once, in its order, and all its pictures are kept as long as it plays: then playing costs next to nothing, however slow
/// the drawing is. 24 pictures of 135 by 240 dots are 3 MB, so twenty clips are 62 MB, and the memory says how many there can be. A clip
/// that is longer or larger is drawn anew in each round, a few pictures ahead. How many of these play goes by what a picture costs.
enum ClipLimits {
    /// Of the clips that are drawn anew in each round: before anything has been measured, and always.
    static let first = 6, least = 2
    /// Of one processor, for all of these together.
    static let share = 0.25
    /// So many of their pictures are drawn ahead: a third of a second.
    static let ahead = 4
    /// Of a clip that has not been opened yet, in bytes.
    static let guess = 24 * 135 * 240 * 4

    /// In bytes, for all clips together. iOS gives a phone of 6 GB somewhat less than that.
    static func memory(ofPhone bytes: UInt64) -> Int { bytes >= 5_500_000_000 ? 64_000_000 : 32_000_000 }

    /// An unfolded Duo shows about twenty tiles. A phone with fewer processors has a small screen, too.
    static func ceiling(processors: Int) -> Int { processors >= 6 ? 20 : 8 }

    /// Whether all pictures of a clip are kept. `bytes`: of all of them. 8 MB are five seconds.
    static func keeps(_ bytes: Int, of memory: Int) -> Bool { bytes <= min(8_000_000, memory / 4) }

    /// How many of those that are drawn anew. `cost`: in seconds, of one picture. `rate`: pictures a second of one clip.
    static func most(cost: Double?, rate: Double, ceiling: Int) -> Int {
        guard let cost, cost > 0, rate > 0 else { return min(first, ceiling) }
        return Int(max(Double(least), min(Double(ceiling), share / (cost * rate))))
    }

    /// Whether a clip can begin while the rest of it is still being drawn, and will not have to wait for it. `pace`: seconds from one
    /// picture to the next. `left`: how many are to be shown before it is at its end.
    static func canBegin(have: Int, of count: Int, pace: Double, left: Int, rate: Double) -> Bool {
        have >= count || have >= ahead && Double(count - have) * pace <= Double(left) / rate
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
