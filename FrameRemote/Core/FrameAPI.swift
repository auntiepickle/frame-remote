import Foundation

/// A document asked for with the tag of the copy at hand.
enum Wanted<T: Sendable>: Sendable {
    case new(T, etag: String?)
    /// The copy still holds.
    case same
}

enum FilterTarget: Hashable, Sendable { case wall, piece(PieceKey) }

enum ControlAction: Hashable, Sendable {
    case next, previous, toggleScreen
    /// Only for a frame whose `app.can` has "screen": an older one does not see `on` and switches to and fro.
    case screen(on: Bool)
    /// In percent.
    case brightness(Int)
}

struct Picture: Sendable {
    var data: Data
    /// It stands for a picture that is still being drawn: ask again after so many seconds, and do not keep it.
    var pendingFor: Double? = nil
    /// The piece it shows, where the frame says so.
    var key: PieceKey? = nil
    /// As the frame sent it, with its quotes.
    var etag: String? = nil
}

/// The frame has no pack yet, and is making one or has its hands full: ask again after so many seconds.
struct PackInTheMaking: Error, Equatable {
    let after: Double
}

/// The answer to `pack`, piece by piece.
enum PackPart: Sendable {
    /// The name of this pack, at which byte the answer begins, and how many the whole pack has.
    case head(id: String, from: Int, size: Int)
    case bytes(Data)
}

/// What the app asks of a frame. Every function throws a FrameError, or a CancellationError when its task was cancelled.
protocol FrameAPI: Sendable {
    func state() async throws -> FrameState
    func collection(etag: String?) async throws -> Wanted<CollectionList>
    func library(etag: String?) async throws -> Wanted<Library>
    func filters() async throws -> Filters
    func noteStyles() async throws -> NoteStyles
    func settings() async throws -> FrameSettings
    func schedule() async throws -> Schedule
    func arcade() async throws -> Arcade
    func arcadeNow() async throws -> ArcadeNow
    func clip(of key: PieceKey, onWall: Bool) async throws -> ClipAnswer
    /// Which pieces have a clip, only from a frame whose `app.can` has "clips".
    func clips(etag: String?) async throws -> Wanted<ClipList>
    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture
    /// The soft pictures of all pieces, only from a frame whose `app.can` has "pack". `id` and `from`: the rest of one that broke off.
    /// `have`: the name of the one that is here whole; if the frame has no other, `take` hears nothing.
    /// `take` gets what comes, as it comes, and says whether it wants more. One try: whoever calls goes on where it was. Throws a
    /// `PackInTheMaking`, too.
    func pack(id: String?, from: Int, have: String?, _ take: @Sendable (PackPart) async throws -> Bool) async throws

    /// `once` names the tap, not the request: "Try again" sends the same one, and the frame then acts only once.
    func control(_ action: ControlAction, once: String) async throws -> Answer
    /// `seconds` is for this showing only, and only for a frame whose `app.can` has "showfor". nil: as long as the piece has.
    func show(_ key: PieceKey, seconds: Int?) async throws -> Answer
    func play(cartridge id: String) async throws -> ArcadeNow
    func setHeart(_ on: Bool, _ key: PieceKey) async throws -> Answer
    func setLess(_ on: Bool, _ key: PieceKey) async throws -> Answer
    func setTakenDown(_ on: Bool, _ key: PieceKey) async throws -> Answer
    func setHold(_ hold: Hold, _ key: PieceKey) async throws -> Answer
    func delete(_ key: PieceKey) async throws
    /// [] = everything
    func hang(_ galleries: [String]) async throws
    /// "" = the wall's again
    func setFilter(_ id: String, for target: FilterTarget) async throws
    func setAutomaticBrightness(_ on: Bool) async throws
    /// Only these keys change.
    func save(settings: [String: JSONValue]) async throws -> FrameSettings
    func putUp(note: String, style: String, effect: String, seconds: Int) async throws -> Answer
    func takeNoteDown() async throws -> Answer
    func dismissMusic() async throws
}

extension FrameAPI {
    /// What an older frame says.
    func clips(etag: String?) async throws -> Wanted<ClipList> {
        throw FrameError.refused(status: 404, message: "")
    }

    func pack(id: String?, from: Int, have: String?, _ take: @Sendable (PackPart) async throws -> Bool) async throws {
        throw FrameError.refused(status: 404, message: "")
    }
}
