import Foundation

/// Where a picture large enough to enlarge and to share comes from: thumbnails have 300 dots on the longer side. nil: nowhere, and then there
/// is no Share and no enlarging, not even a button at rest.
enum LargeSource: Equatable, Sendable {
    /// It hangs now and stands still: the wall in full size, as it looks there. Of a piece that moves the frame gives half of that.
    case wall
    /// The file, as it was once added. 0 bytes: the frame did not say how many.
    case file(bytes: Int)

    /// The file before the wall: it has more, and no filter. `state` must be one that the frame has just sent, see `pieceInSight`.
    init?(_ piece: Piece, _ state: FrameState?, can: Set<String>) {
        if piece.isPicture {
            self = .file(bytes: piece.size ?? 0)
        } else if !piece.moves, can.contains("sharp"), state?.pieceInSight == piece.key {
            self = .wall
        } else {
            return nil
        }
    }

    /// Minutes on a slow link: only after a tap.
    var needsAsking: Bool {
        switch self {
        case .wall: return false
        case .file(let bytes): return bytes > 8_000_000
        }
    }
}

extension PictureStore {
    /// The large picture, as it comes. It does not wait in the queue, and would hold one of its two places for minutes.
    func large(_ piece: Piece, _ source: LargeSource) async throws -> Data {
        switch source {
        case .file:
            return try await ask("/file", [("key", piece.key)]).data
        case .wall:
            let picture = try await ask("/preview.png", [("f", "webp"), ("w", "1080")])
            // The wall may have gone on since somebody opened the piece.
            guard picture.key == piece.key else { throw PictureError.anotherPiece }
            return picture.data
        }
    }
}
