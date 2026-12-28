import Foundation

/// Which pictures are worth having first, in the order in which somebody will come across them. Plain values of one moment.
struct ReadyPlan {
    var galleries: [Gallery] = []
    var pieces: [PieceKey: Piece] = [:]
    /// The names of the galleries that hang; [] = everything.
    var hanging: [String] = []
    /// What hangs now, and what comes after it.
    var wall: [PieceKey] = []
    /// The drawn ones, as the page of games has them.
    var games: [Piece] = []
    var storage: [Piece] = []

    /// As many as a phone shows of a gallery before anybody scrolls, and of the games.
    static let screenful = 9, gamesInSight = 6

    /// The sharp ones of the waiting step: the cover of each gallery, what hangs now and next, the first games. How many of them come is
    /// a question of their bytes.
    var first: [PictureRef] { unique(covers + tiles(wall) + tiles(gamesFirst)) }

    /// For a frame that cannot send the soft ones in one answer: the small ones of the covers, of what hangs, and of the first
    /// screenful of each gallery, one row after the other, so that no gallery has all while another has nothing.
    var small: [PictureRef] {
        let hangs = Array(hung.prefix(ReadyPlan.screenful))
        var rows: [PieceKey] = []
        for at in 0..<ReadyPlan.screenful {
            for gallery in galleries {
                let keys = listed(gallery)
                if at < keys.count { rows.append(keys[at]) }
            }
        }
        let keys = wall + hangs + gamesFirst + rows
        return unique(covers.map { ReadyPlan.small($0) } + keys.compactMap { pieces[$0]?.small })
    }

    /// Everything, for the quiet time after the start: what hangs, the first screenful of each gallery, the large pictures at the head of
    /// each if the frame makes them small enough, and the rest.
    func all(can: Set<String>) -> [PictureRef] {
        let firsts = galleries.flatMap { listed($0).prefix(ReadyPlan.screenful) }
        let heads: [PictureRef] = !can.contains("large") ? [] : galleries.compactMap { gallery -> PictureRef? in
            guard let cover = gallery.covers?.first, let piece = pieces[cover.key], piece.isPicture else { return nil }
            return .page(cover.key, t: PictureRef.stamp(cover.t ?? piece.mtime))
        }
        let rest = galleries.flatMap { listed($0) } + games.map { $0.key } + storage.map { $0.key }
        let refs = covers + tiles(wall + hung + gamesFirst + firsts) + heads + tiles(rest)
        // One without a time may look different tomorrow, and is not kept.
        return unique(refs).filter { $0.isForGood }
    }

    // MARK: Parts

    private var covers: [PictureRef] {
        galleries.compactMap { gallery in
            guard let cover = gallery.covers?.first else { return nil }
            return .tile(cover.key, t: PictureRef.stamp(cover.t ?? pieces[cover.key]?.mtime))
        }
    }

    private var hung: [PieceKey] {
        galleries.filter { hanging.contains($0.name) }.flatMap { listed($0) }
    }

    private var gamesFirst: [PieceKey] { games.prefix(ReadyPlan.gamesInSight).map { $0.key } }

    /// As a page lists them.
    private func listed(_ gallery: Gallery) -> [PieceKey] {
        (gallery.keys ?? []).filter { key in
            guard let piece = pieces[key] else { return false }
            return piece.hidden != true && piece.twinOf == nil && piece.layoutOf == nil && piece.needsConfirm != true
        }
    }

    /// Not of one that the frame could not read: it has no picture.
    private func tiles(_ keys: [PieceKey]) -> [PictureRef] {
        keys.compactMap { key in pieces[key].flatMap { $0.error == nil ? $0.tile : nil } }
    }

    private static func small(_ ref: PictureRef) -> PictureRef {
        if case .tile(let key, let t) = ref { return .small(key, t: t) }
        return ref
    }

    private func unique(_ refs: [PictureRef]) -> [PictureRef] {
        var seen: Set<PictureRef> = []
        return refs.filter { seen.insert($0).inserted }
    }
}

extension ReadyPlan {
    @MainActor init(_ store: FrameStore) {
        let media = store.state?.media
        self.init(galleries: store.groups.flatMap { $0.galleries }, pieces: store.pieces, hanging: store.hanging ?? [],
                  wall: [media?.current?.key, media?.upNext?.key].compactMap { $0 },
                  games: store.games.filter { !$0.holdsCartridges }, storage: store.storage)
    }
}
