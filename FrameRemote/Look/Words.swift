import Foundation

/// The names that may still change, and the one word for each thing. Every other text stands where it is used. Groups of galleries
/// are not here on purpose: their names come from the frame.
enum Words {
    /// The app's own name, as it stands under its icon.
    static let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

    // The tabs
    static let wall = "Now"
    static let collection = "Collection"
    static let games = "Games"
    static let frame = "Frame"

    // Places
    static let add = "Add"
    static let photos = "Photo or video"
    static let note = "Note"
    static let hanging = "On the wall"
    static let storage = "Storage"

    // Things
    static let gallery = "gallery"
    static let piece = "piece"

    // A piece
    static let heart = "More often"
    static let less = "Less often"
    static let takeDown = "Take down"
    static let delete = "Delete from the frame"
    /// One piece, a photo, a note.
    static let hangNow = "Hang now"
    /// A game.
    static let play = "Play on frame"
    static let next = "Next"
    static let previous = "Previous"

    // A gallery
    static let hang = "Hang"
    static let takeOff = "Take off the wall"

    /// Undoes both: for a piece and for the former wall.
    static let putBack = "Put back"

    // Everywhere
    static let send = "Send"
    static let tryAgain = "Try again"
    static let done = "Done"
    static let back = "Back"
    static let unlock = "Unlock"
    static let turnOn = "Turn on"
    static let silent = "Can't reach the frame"
}
