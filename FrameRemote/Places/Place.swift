import CoreGraphics

/// What opens over the wall. One lies over the other, and the last one is in front.
enum Place: Hashable, Sendable {
    /// The three of the row.
    case collection, games, frame
    case gallery(String), storage, hanging
    case piece(PieceKey), more, connection

    static let first: [Place] = [.collection, .games, .frame]

    /// How a panel stands below the wall. nil: this is a page, which has the screen for itself.
    var panel: Panel? {
        switch self {
        case .collection, .games, .gallery, .storage, .hanging: return nil
        case .piece: return Panel(height: 520, share: 0.55, hidesName: true)
        case .frame: return Panel(height: 418, share: 0.6, isShort: true)
        case .more: return Panel(height: 338, share: 0.6, isShort: true)
        case .connection: return Panel(height: 390, share: 0.6, isShort: true)
        }
    }

    /// A panel that was opened from another one.
    var isDeeper: Bool { self == .more || self == .connection }

    var title: String {
        switch self {
        case .collection: return Words.collection
        case .games: return Words.games
        case .frame: return Words.frame
        case .gallery(let name): return name
        case .storage: return Words.storage
        case .hanging: return Words.hanging
        case .piece: return ""
        case .more: return "More settings"
        case .connection: return "Connection"
        }
    }
}

extension Place {
    /// What lies over each other on the screen. Where a page takes no place from anything else, there always is one: the Collection, also
    /// below whatever was opened without it.
    static func shown(_ way: [Place], hasPlaceForPage: Bool) -> [Place] {
        guard hasPlaceForPage, way.first != .collection, way.first != .games else { return way }
        return [.collection] + way
    }
}

/// A piece of glass that leaves the wall in sight.
struct Panel: Equatable {
    /// What is on it needs this much, with ordinary letters. It is never measured: what does not fit is reached by scrolling.
    var height: CGFloat
    /// It takes no more than this of the room between the clock and the row.
    var share: CGFloat
    /// It takes more than its share where it can then be seen whole.
    var isShort = false
    /// It has a title of its own, so the name of what hangs need not be seen beside it.
    var hidesName = false

    /// For a piece that lies in Storage: there is little to be done with it, and the picture gets the room.
    static let stored = Panel(height: 260, share: 0.6, isShort: true, hidesName: true)
    /// How much higher a panel is while a line stands above its list.
    static let line: CGFloat = 52
}

/// What a page or a panel may use of its place.
struct PlaceRoom: Equatable {
    /// It covers the window; else it stands beside the picture.
    var isWhole = false
    var width: CGFloat = 0
    /// Below the clock.
    var top: CGFloat = 0
    /// Where a page's title begins: below the button that leads back, if there is one.
    var title: CGFloat = 0
    /// At the right of the title, for the round button.
    var trailing: CGFloat = 0
    /// The row lies over this much of the lower end: a list scrolls behind it, and ends above it.
    var foot: CGFloat = 0
    /// How high a gallery's band is.
    var band: CGFloat = 130

    /// Left and right of words.
    var side: CGFloat { isWhole ? 20 : 8 }
}
