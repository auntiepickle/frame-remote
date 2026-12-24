import Foundation

/// What can be done with a piece in a list, without opening it.
@MainActor
struct GalleryDeeds {
    let store: FrameStore
    let piece: Piece
    /// The page covers the wall.
    let isWhole: Bool
    let model: AppModel

    var name: WallPiece { WallWords.piece(piece.key, title: nil, piece) }

    /// Only as long as the frame says so.
    var hangs: Bool { store.link == .fresh && store.state?.media?.current?.key == piece.key }

    /// It is on its way to the wall, or into Storage: until that is done nothing can be done with it.
    var isResting: Bool { !store.link.isLost && (store.going?.key == piece.key || store.isWaiting(.takenDown(piece.key))) }

    func hang() {
        store.show(piece.key)
        // What could not be sent has not begun, and the store says why.
        if store.going?.key == piece.key { model.lookAtWall() }
    }

    func toggleHeart() { store.setHeart(piece.favourite != true, piece.key) }

    /// Nothing on the tile shows it, so it is said.
    func toggleLess() {
        let isLess = piece.less != true
        store.setLess(isLess, piece.key)
        guard store.isWaiting(.less(piece.key)) else { return }
        let isInOrder = store.state?.media?.playlist?.shuffleMode == "off"
        store.notice = Notice(text: GalleryDeeds.answer(isLess: isLess, isInOrder: isInOrder))
    }

    /// The tile is gone then, and with it the menu: the way back stands at the foot.
    func takeDown() {
        let wasInSight = hangs && !store.isScreenOff, key = piece.key
        store.takeDown(key)
        guard store.isWaiting(.takenDown(key)) else { return }
        let text = "Taken down. It's in \(Words.storage)."
        store.notice = Notice(text: text, button: Words.putBack, seconds: 15) { [weak store = self.store] in
            store?.putBack(key, onTheWall: wasInSight)
        }
    }

    func putBack() { store.putBack(piece.key, onTheWall: false) }

    func delete() { store.delete(piece.key) }

    nonisolated static func answer(isLess: Bool, isInOrder: Bool) -> String {
        if isInOrder { return "The wall plays in order; this changes nothing now." }
        return isLess ? "You'll see this half as often." : "You'll see this as often as the others."
    }
}
