import Foundation

/// A picture that a screen can ask for. `t` and `stamp` name the state of what it shows: a changed piece has another `t`, and so its
/// picture is another one.
enum PictureRef: Hashable, Sendable {
    /// 160 dots on the longer side, visibly soft, and 3 KB: there while the others are on their way.
    case small(PieceKey, t: Int?)
    /// 300 dots.
    case tile(PieceKey, t: Int?)
    /// 960 dots, or the file itself from an older frame; only for a piece that is a picture.
    case page(PieceKey, t: Int?)
    /// The first pieces of a gallery in one picture: three uprights side by side, or a square of four.
    case cover([Gallery.Cover], isRow: Bool)
    /// The wall as it is now, while this piece hangs. `stamp` changes with whatever changes its look; `width` nil: 270 dots.
    case wall(PieceKey, stamp: String, width: Int?)
    /// The piece through a filter; nil: the piece on the wall.
    case filter(String, PieceKey?)
    /// A note as the frame would show it.
    case note(text: String, style: String, effect: String)

    /// nil: an empty gallery.
    init?(cover gallery: Gallery, can: Set<String>) {
        let covers = gallery.covers ?? []
        guard let first = covers.first else { return nil }
        if covers.count >= 3, can.contains("coverrow") {
            self = .cover(Array(covers.prefix(3)), isRow: true)
        } else if covers.count >= 4 {
            self = .cover(Array(covers.prefix(4)), isRow: false)
        } else {
            self = .tile(first.key, t: PictureRef.stamp(first.t))
        }
    }

    /// The one piece that it shows as it is, if it does.
    var piece: PieceKey? {
        switch self {
        case .small(let key, _), .tile(let key, _), .page(let key, _): return key
        case .cover, .wall, .filter, .note: return nil
        }
    }

    /// The frame's times are whole seconds, but JSON has no whole numbers. nil: none, or no time at all.
    static func stamp(_ time: Double?) -> Int? {
        time.flatMap { Int(exactly: $0.rounded(.down)) }
    }
}

extension Piece {
    var small: PictureRef { .small(key, t: PictureRef.stamp(mtime)) }
    var tile: PictureRef { .tile(key, t: PictureRef.stamp(mtime)) }
    var page: PictureRef { .page(key, t: PictureRef.stamp(mtime)) }
}

// How the store asks for each, and how long it holds it.
extension PictureRef {
    /// Tells it from every other, also as the name of its file. All pictures of the wall with one piece on it share theirs: the newest
    /// takes the place of the last.
    var name: String {
        switch self {
        case .small(let key, let t): return PictureRef.joined("small", key, PictureRef.text(t))
        case .tile(let key, let t): return PictureRef.joined("tile", key, PictureRef.text(t))
        case .page(let key, let t): return PictureRef.joined("page", key, PictureRef.text(t))
        case .cover(let covers, let isRow):
            let parts = covers.flatMap { [$0.key, PictureRef.text(PictureRef.stamp($0.t))] }
            return PictureRef.joined([isRow ? "row" : "square"] + parts)
        case .wall(let key, _, _): return PictureRef.joined("wall", key)
        case .filter(let id, let key): return PictureRef.joined("filter", id, key ?? "")
        case .note(let text, let style, let effect): return PictureRef.joined("note", text, style, effect)
        }
    }

    /// The frame's name for this very state is part of the request, so that the picture never has to be asked for again.
    var isForGood: Bool {
        switch self {
        case .small(_, let t), .tile(_, let t), .page(_, let t): return t != nil
        case .cover(let covers, _): return covers.allSatisfy { PictureRef.stamp($0.t) != nil }
        case .wall, .filter, .note: return false
        }
    }

    /// For how many seconds a picture that is in memory is shown without asking the frame again.
    var lifetime: TimeInterval {
        if isForGood { return .infinity }
        switch self {
        case .small, .tile, .page, .cover: return 3600      // a web page: its picture is the last one that was drawn
        case .filter(_, let key): return key == nil ? 0 : 3600
        case .note: return 120
        case .wall: return 0
        }
    }

    /// Smaller goes first, among those in sight: the wall and what somebody waits for, then something soft for every tile, and only then
    /// the sharper ones.
    var order: Int {
        switch self {
        case .wall, .filter, .note: return 0
        case .small: return 1
        case .cover, .tile: return 2
        case .page: return 3
        }
    }

    /// Path and query. `.page` as a thumbnail of 960 dots; for a frame without "large" the store asks for the file.
    var request: (path: String, query: [(String, String)]) {
        let webp = ("f", "webp")
        switch self {
        case .small(let key, let t):
            return ("/thumb", [("key", key)] + PictureRef.time(t) + [webp, ("s", "160")])
        case .tile(let key, let t):
            return ("/thumb", [("key", key)] + PictureRef.time(t) + [webp])
        case .page(let key, let t):
            return ("/thumb", [("key", key)] + PictureRef.time(t) + [webp, ("s", "960")])
        case .cover(let covers, let isRow):
            var query = covers.enumerated().map { ("k\($0.offset)", $0.element.key) }
            if isRow { query.append(("shape", "row")) }
            // One without a time may look different tomorrow, and so may the whole.
            if isForGood { query += PictureRef.time(covers.compactMap { PictureRef.stamp($0.t) }.max()) }
            return ("/cover", query + [webp])
        case .wall(_, _, let width):
            // Also for the 270 dots that come without it: only then does the frame say which piece the picture shows.
            return ("/preview.png", [webp, ("w", String(width ?? 270))])
        case .filter(let id, let key):
            var query = [("id", id), ("w", "160")]
            if let key { query.append(("k", key)) }
            return ("/filter/preview.webp", query)
        case .note(let text, let style, let effect):
            return ("/notes/preview.webp", [("text", text), ("style", style), ("effect", effect), ("w", "360")])
        }
    }

    private static func time(_ t: Int?) -> [(String, String)] {
        t.map { [("t", String($0))] } ?? []
    }

    private static func text(_ t: Int?) -> String { t.map { String($0) } ?? "" }

    /// A key may hold anything but a zero.
    private static func joined(_ parts: String...) -> String { joined(parts) }
    private static func joined(_ parts: [String]) -> String { parts.joined(separator: "\0") }
}
