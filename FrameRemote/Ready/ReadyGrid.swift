import CoreGraphics

/// What the wall of small pictures has to go by, in whole points of the window.
struct ReadySpace: Equatable {
    var size = CGSize.zero
    /// Dots per point.
    var scale: CGFloat = 3
    var wall = CGRect.zero
    /// Above this the clock stands.
    var clock: CGFloat = 0
    /// The large picture, which lies over the tiles. nil: there is none, and none will come.
    var picture: CGRect? = nil
    /// Somebody wants no transparency, or more contrast: then nothing hangs behind the clock.
    var isPlain = false
}

/// The places of the small pictures: over the whole wall, upright, with a thin line between them, and in the order in which they are taken:
/// always the free one that is nearest to the large picture. So at every moment they are one closed shape around it. No place moves while
/// the window stays as it is.
struct ReadyGrid: Equatable {
    /// All places of the wall, by rows.
    private(set) var frames: [CGRect] = []
    /// How bright each is. 0: nothing hangs there.
    private(set) var lights: [Double] = []
    /// Those that can be taken, the first one first.
    private(set) var order: [Int] = []

    static let gap: CGFloat = 3
    /// Behind the clock, so that it can be read: white letters over a white picture still have more than 7:1.
    static let dim = 0.25
    /// The soft pictures have 64 dots on the longer side. Up to three dots of the screen for each of them look soft and not coarse, at the
    /// distance at which a phone is held.
    static let dots: CGFloat = 64, most: CGFloat = 3

    /// So high is a tile at most: 64 points on a phone, 96 on an iPad.
    static func height(_ scale: CGFloat) -> CGFloat { dots * most / max(1, scale) }

    init() {}

    init(_ space: ReadySpace) {
        let wall = space.wall, gap = ReadyGrid.gap, highest = ReadyGrid.height(space.scale)
        guard wall.width > 2 * gap, wall.height > 2 * gap else { return }
        // Whole ones only, so many that none is larger than it may be.
        let columns = ((wall.width - gap) / (highest * 9 / 16 + gap)).rounded(.up)
        let width = (wall.width - gap) / columns - gap
        let rows = ((wall.height - gap) / (width * 16 / 9 + gap)).rounded(.up)
        let height = (wall.height - gap) / rows - gap
        let covered = space.picture?.insetBy(dx: -2, dy: -2)
        let middle = space.picture ?? CGRect(x: wall.midX, y: wall.midY, width: 0, height: 0)

        var ranks: [(at: Int, rank: CGFloat)] = []
        for row in 0..<Int(rows) {
            for column in 0..<Int(columns) {
                let frame = CGRect(x: wall.minX + gap + CGFloat(column) * (width + gap), y: wall.minY + gap + CGFloat(row) * (height + gap),
                                   width: width, height: height)
                let at = frames.count, isWritten = frame.minY < space.clock - 10
                frames.append(frame)
                // Nobody would see it.
                let isCovered = covered?.contains(frame) ?? false
                let light = isCovered || (isWritten && space.isPlain) ? 0 : isWritten ? ReadyGrid.dim : 1
                lights.append(light)
                guard light > 0 else { continue }
                // Among those that are as near, not one side after the other.
                let rank = ReadyGrid.distance(CGPoint(x: frame.midX, y: frame.midY), middle) + ReadyGrid.noise(at) * width * 0.3
                ranks.append((at: at, rank: rank))
            }
        }
        order = ranks.sorted { $0.rank < $1.rank }.map { $0.at }
    }

    /// From the nearest point of a rectangle.
    private static func distance(_ point: CGPoint, _ place: CGRect) -> CGFloat {
        let x = max(place.minX - point.x, 0, point.x - place.maxX), y = max(place.minY - point.y, 0, point.y - place.maxY)
        return (x * x + y * y).squareRoot()
    }

    /// Between 0 and 1, and always the same for one place.
    private static func noise(_ at: Int) -> CGFloat {
        var number = UInt64(at + 1) &* 0x9E37_79B9_7F4A_7C15
        number = (number ^ (number >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number ^= number >> 27
        return CGFloat(number % 1000) / 1000
    }
}

/// Which place each picture has: the first one the first, and so on. Whoever has one keeps it.
struct ReadyHanging: Equatable {
    /// By the number of the picture.
    private(set) var places: [Int] = []

    init() {}

    /// Until so many hang, or every place is taken.
    mutating func hang(_ count: Int, in order: [Int]) {
        guard places.count < count else { return }
        let taken = Set(places)
        for place in order where !taken.contains(place) {
            places.append(place)
            if places.count >= count { return }
        }
    }
}
