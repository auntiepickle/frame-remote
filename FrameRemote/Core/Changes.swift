import Foundation

/// Something that was changed here and is not confirmed yet: views ask `isWaiting(_:)`.
enum Mark: Hashable {
    case heart(PieceKey), less(PieceKey), takenDown(PieceKey), hold(PieceKey), deleted(PieceKey), filter(FilterTarget)
    case hang, interval, screen, brightness, automatic, note, music

    /// The documents of the frame in which the change can be seen, all of which have to catch up.
    var documents: Set<Changes.Document> {
        switch self {
        case .heart, .less, .hold, .filter(.piece): return [.state, .library]
        case .takenDown, .deleted: return [.state, .library, .collection]
        case .hang: return [.state, .collection]
        case .filter(.wall), .interval, .screen, .brightness, .automatic, .note, .music: return [.state]
        }
    }

    /// Whether a later change with this mark leaves nothing of an earlier one with that. "More of this" and "Less of this" are
    /// one choice: the frame takes the one back when it gets the other. So are a brightness and the automatic.
    fileprivate func replaces(_ other: Mark) -> Bool {
        switch (self, other) {
        case (.heart(let key), .less(let otherKey)), (.less(let key), .heart(let otherKey)): return key == otherKey
        case (.brightness, .automatic), (.automatic, .brightness): return true
        default: return self == other
        }
    }
}

/// What was changed here, laid over what the frame said. A change stays until *every* document that shows it has caught up: a
/// heart lives in /state and in /library.json, and dropped after the first it would vanish from the tiles until the second.
struct Changes {
    enum Document: Hashable { case state, library, collection }

    /// What is on the screens.
    struct Seen {
        var state: FrameState? = nil
        var pieces: [PieceKey: Piece] = [:]
        var groups: [GalleryGroup] = []

        /// Without what the other documents say.
        fileprivate func only(_ document: Document) -> Seen {
            switch document {
            case .state: return Seen(state: state)
            case .library: return Seen(pieces: pieces)
            case .collection: return Seen(groups: groups)
            }
        }
    }

    private struct Change {
        let id: UUID
        let mark: Mark
        var documents: Set<Document>
        let isIn: (Seen) -> Bool
        let apply: (inout Seen) -> Void
        var confirmedAt: Date? = nil
    }

    /// The frame switches its screen, takes a note down and dismisses music only after it has answered. So a document may still
    /// show the old for a while, and only one that was asked for so much later is believed against the change.
    private static let patience: TimeInterval = 5

    private var changes: [Change] = []

    /// `documents` is `mark.documents`, unless this very change shows in fewer. `isIn` gets what one document says and nothing of
    /// the others, and says true where that has nothing to say: a piece that is not on the wall is not in /state.
    mutating func add(_ mark: Mark, in documents: Set<Document>, isIn: @escaping (Seen) -> Bool,
                      apply: @escaping (inout Seen) -> Void) -> UUID {
        let change = Change(id: UUID(), mark: mark, documents: documents, isIn: isIn, apply: apply)
        changes.append(change)
        return change.id
    }

    /// The frame said yes.
    mutating func confirmed(_ id: UUID, at date: Date) {
        guard let index = changes.firstIndex(where: { $0.id == id }) else { return }
        changes[index].confirmedAt = date
        // An earlier one of the same kind can no longer come true. Left in, it would show again as soon as this one is through.
        let mark = changes[index].mark
        let earlier = Set(changes[..<index].filter { mark.replaces($0.mark) }.map { $0.id })
        changes.removeAll { earlier.contains($0.id) }
    }

    /// The frame said no, or nothing.
    mutating func takenBack(_ id: UUID) {
        changes.removeAll { $0.id == id }
    }

    /// Done with `document` if it was asked for after the confirmation, and either shows the change or was asked for 5 s after it
    /// or later. The change goes when all its documents are done.
    mutating func settle(_ document: Document, askedAt: Date, seen: Seen) {
        let part = seen.only(document)
        for index in changes.indices {
            guard let confirmedAt = changes[index].confirmedAt, askedAt > confirmedAt else { continue }
            if changes[index].isIn(part) || askedAt.timeIntervalSince(confirmedAt) >= Changes.patience {
                changes[index].documents.remove(document)
            }
        }
        changes.removeAll { $0.confirmedAt != nil && $0.documents.isEmpty }
    }

    /// In the order in which they were made.
    func over(_ seen: Seen) -> Seen {
        var result = seen
        for change in changes { change.apply(&result) }
        return result
    }

    func isWaiting(_ mark: Mark) -> Bool {
        changes.contains { $0.mark == mark && $0.confirmedAt == nil }
    }
}
