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
        case .frame: return Panel(height: 338, share: 0.6)
        case .more: return Panel(height: 338, share: 0.6)
        case .connection: return Panel(height: 338, share: 0.6)
        }
    }

    /// A panel that was opened from another one.
    var isDeeper: Bool { self == .more || self == .connection }

    var title: String {
        switch self {
        case .collection: return Words.collection
        case .games: return Words.games
        case .frame, .more: return Words.frame
        case .gallery(let name): return name
        case .storage: return Words.storage
        case .hanging: return Words.hanging
        case .piece: return ""
        case .connection: return "Connection"
        }
    }
}

/// A piece of glass that leaves the wall in sight.
struct Panel: Equatable {
    /// What is on it needs this much, with ordinary letters. It is never measured: what does not fit is reached by scrolling.
    var height: CGFloat
    /// It takes no more than this of the room between the clock and the row.
    var share: CGFloat
    /// It has a title of its own, so the name of what hangs need not be seen beside it.
    var hidesName = false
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

    /// Left and right of words.
    var side: CGFloat { isWhole ? 20 : 8 }
}
