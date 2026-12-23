import CoreGraphics

/// Where the screen folds, in the coordinates of the view that was asked, with the margins that iOS wants kept clear.
struct Fold: Equatable, Sendable {
    var frame: CGRect
    /// The phone is bent there. A fold of a phone that lies flat is known, too, so that what lies beside it need not move.
    var isActive: Bool

    /// It runs from top to bottom: the phone opens like a book.
    var isUpright: Bool { frame.height > frame.width }
}
