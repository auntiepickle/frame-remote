import Foundation

/// The galleries, and which of them hang: what the pages say of that, and what they offer. A plain value, taken from the store at one
/// moment.
struct CollectionWall: Equatable {
    /// What can be done with one gallery.
    enum Choice: Equatable {
        /// `canJoin`: others hang, and this one could hang beside them.
        case hang(canJoin: Bool)
        /// `canLeave`: another one hangs as well. A wall without any name would be everything on the frame.
        case hangs(canLeave: Bool)
        /// Nothing is in it, so there is nothing to hang.
        case nothing
    }

    /// The words of the row that stands above the galleries.
    struct Row: Equatable {
        var names: String
        var second: String
        /// It says what hung before, and offers it.
        var canPutBack = false
    }

    /// Names of galleries; [] = everything on the frame; nil: not known.
    var hanging: [String]?
    /// All that the frame has, each once.
    var galleries: [Gallery] = []
    /// How long each piece stays, as the frame said last.
    var minutes: Double? = nil
    /// Hung here and not confirmed yet: the frame has said its `minutes` of the wall before.
    var isNew = false

    func hangs(_ gallery: Gallery) -> Bool { hanging?.contains(gallery.name) ?? (gallery.onWall ?? false) }

    func choice(for gallery: Gallery) -> Choice {
        let hasOthers = (hanging ?? []).contains { $0 != gallery.name }
        if hangs(gallery) { return .hangs(canLeave: hasOthers) }
        return gallery.count == 0 ? .nothing : .hang(canJoin: hasOthers)
    }

    /// In the order of the wall. A name that the lists do not have is left out.
    var hangingGalleries: [Gallery] {
        (hanging ?? []).compactMap { name in galleries.first { $0.name == name } }
    }

    /// The first gallery on the wall that has a time of its own sets it for all of them.
    var timeSetter: Gallery? { hangingGalleries.first { ($0.intervalMinutes ?? 0) > 0 } }

    var minutesEach: Double? { timeSetter?.intervalMinutes ?? (isNew ? nil : minutes) }

    /// How many pieces hang. nil: not known.
    var count: Int? {
        guard let hanging else { return nil }
        let shown = hanging.isEmpty ? galleries : hangingGalleries
        guard !shown.isEmpty, hanging.isEmpty || shown.count == hanging.count else { return nil }
        if shown.count == 1 { return shown[0].count ?? shown[0].keys?.count }
        // A piece can be in more than one of them.
        var all: Set<PieceKey> = []
        for gallery in shown {
            guard let keys = gallery.keys else { return nil }
            all.formUnion(keys)
        }
        return all.count
    }

    /// `former`: what hung before somebody has hung something here. nil: it is not known what hangs.
    func row(former: [String]?) -> Row? {
        guard let hanging else { return nil }
        let names = CollectionWall.names(hanging)
        if let former { return Row(names: names, second: CollectionWall.before(former), canPutBack: true) }
        guard let count else { return Row(names: names, second: "") }
        let pieces = CollectionWall.pieces(count)
        guard count > 1, let time = minutesEach.flatMap({ PieceTime.text(minutes: $0) }) else { return Row(names: names, second: pieces) }
        return Row(names: names, second: "\(pieces), \(time) each")
    }

    /// Those that a piece is in.
    func galleries(with key: PieceKey) -> [Gallery] { galleries.filter { $0.keys?.contains(key) == true } }

    // MARK: Words

    static func names(_ wall: [String]) -> String { wall.isEmpty ? "Everything on the frame" : wall.joined(separator: ", ") }

    static func before(_ wall: [String]) -> String { "Before: \(names(wall))" }

    static func pieces(_ count: Int) -> String {
        switch count {
        case 0: return "No pieces"
        case 1: return "1 piece"
        default: return "\(count.formatted()) pieces"
        }
    }
}

extension CollectionWall {
    @MainActor
    init(_ store: FrameStore) {
        var seen: Set<String> = []
        self.init(hanging: store.hanging, galleries: store.groups.flatMap { $0.galleries }.filter { seen.insert($0.name).inserted },
                  minutes: store.state?.media?.playlist?.intervalMinutes, isNew: store.isWaiting(.hang))
    }
}
