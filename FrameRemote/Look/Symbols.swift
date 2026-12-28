/// iOS's own symbols, filled and heavy, one for each thing. A name that iOS does not know shows nothing at all, so a test asks for each.
enum Symbols {
    static let previous = "chevron.left"
    static let next = "chevron.right"
    static let less = "hand.thumbsdown.fill"
    static let takeDown = "archivebox.fill"
    static let more = "heart.fill"
    static let collection = "square.grid.2x2.fill"
    static let games = "gamecontroller.fill"
    static let frame = "inset.filled.rectangle.portrait"
    /// The picture alone again.
    static let whole = "arrow.up.left.and.arrow.down.right"
    /// Out of the whole screen again.
    static let smaller = "arrow.down.right.and.arrow.up.left"
    static let done = "xmark"
    static let power = "power"
    static let silent = "wifi.slash"
    /// The last digit again.
    static let delete = "delete.left.fill"
    /// A tap opens a menu here.
    static let menu = "chevron.down"
    static let putBack = "arrow.uturn.backward"
    /// Off the frame, for good.
    static let trash = "trash.fill"
    /// A game, on the frame.
    static let play = "play.fill"
    static let dimmer = "minus"
    static let brighter = "plus"
    static let sync = "arrow.triangle.2.circlepath"

    static let all = [previous, next, less, takeDown, more, collection, games, frame, whole, smaller, done, power, silent, delete,
                      menu, putBack, trash, play, dimmer, brighter, sync]
}
