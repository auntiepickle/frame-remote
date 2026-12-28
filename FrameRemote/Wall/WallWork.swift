import Accessibility
import SwiftUI
import UIKit

/// What the screen does, apart from how it looks: what it wants from store and pictures, what a tap does, and what runs while it is there.
extension WallSurface {
    // MARK: What there is

    var isOff: Bool { store.isScreenOff }
    var isLost: Bool { store.link.isLost }

    var now: WallNow {
        // The picture may be a moment behind the frame, and the words wait for it.
        let late = screen.isWaiting ? Going(key: nil, title: nil, step: .onItsWay) : nil
        return WallNow(link: store.link, state: store.state, stateAt: store.stateAt, going: store.going ?? late,
                       failure: store.notice?.text, failureButton: store.notice?.button, answer: screen.answer,
                       isTrying: screen.isTrying, isSlow: screen.isSlow, hasArrived: screen.hasArrived, darkUntil: screen.darkUntil)
    }

    private func wish(isInSight: Bool) -> WallWanted {
        let state = store.state, media = state?.media
        guard let current = media?.current else {
            // Between two pieces the frame may name none for a moment.
            let isEmpty = media == nil || media?.rotationAssets == 0
            return WallWanted(piece: isEmpty ? nil : screen.piece, isCovered: true, isWhole: screen.isWhole)
        }
        let known = store.pieces[current.key], isCovered = WallWords.isCovered(state)
        let filter = current.filter?.id ?? ""
        let canAsk = store.link == .fresh && media?.screenOn != false
        var wanted = WallWanted(piece: WallWords.piece(current, known), mtime: current.mtime ?? known?.mtime)
        let above = isCovered ? "\(state?.pixel?.text ?? "") \(state?.pixel?.style ?? "") \(state?.pixel?.effect ?? "")" : nil
        wanted.look = "\(wanted.mtime ?? 0) | \(filter) | \(above ?? "-") | \(media?.notice == nil)"
        wanted.isCovered = isCovered
        wanted.isWhole = WallWords.isWhole(state, known)
        let moves = known?.moves ?? (current.medium == "moving" || current.medium == "live")
        wanted.width = store.can.contains("sharp") ? (moves ? 540 : 1080) : nil
        wanted.isPlain = known?.isPicture == true && !isCovered && (filter.isEmpty || filter == "original")
        wanted.canAsk = canAsk
        wanted.isWatched = current.isGame && canAsk && !isCovered && isInSight && !isReduced && phase == .active && model.sheet == nil
            && !model.sparesData
        return wanted
    }

    /// The piece whose panel is open.
    var viewed: PieceKey? {
        if case .piece(let key)? = model.way.last { return key }
        return nil
    }

    /// What of `going` matters for the picture held in front: not how far it is.
    private struct Coming: Equatable {
        var key: PieceKey?
        var title: String?
        var isThere: Bool
        var isFailed = false
        var isKnown = false

        init(_ going: Going?, _ key: PieceKey?, isKnown: Bool) {
            self.key = key
            title = going?.title
            isThere = going != nil
            if case .failed? = going?.step { isFailed = true }
            self.isKnown = isKnown
        }
    }

    // MARK: What a tap does

    /// For the piece that is shown on the wall, or for the one whose panel is open.
    func deeds(for piece: WallPiece?) -> WallDeeds {
        let key = piece?.key
        let current = store.state?.media?.current.flatMap { $0.key == key ? $0 : nil }, known = key.flatMap { store.pieces[$0] }
        let isLess = (current?.less ?? known?.less) == true, isMore = (current?.favourite ?? known?.favourite) == true
        var deeds = WallDeeds(piece: piece, isLess: isLess, isMore: isMore)
        deeds.isLost = isLost
        deeds.isOff = isOff
        deeds.canGoBack = store.state?.media?.history?.back != 0
        deeds.previous = { goOn { store.previous() } }
        deeds.next = { goOn { store.next() } }
        guard let piece else { return deeds }
        deeds.isLessWaiting = store.isWaiting(.less(piece.key))
        deeds.isMoreWaiting = store.isWaiting(.heart(piece.key))
        let isOther = piece.key != screen.piece?.key
        // What is only on its way rests, too, until it hangs.
        let isComing = store.going?.key == piece.key || !isOther && (screen.isWaiting || screen.coming != nil)
        deeds.isResting = !isLost && (store.isWaiting(.takenDown(piece.key)) || isComing)
        deeds.less = {
            store.setLess(!isLess, piece.key)
            say(.less, if: !isLess && store.isWaiting(.less(piece.key)))
        }
        deeds.more = {
            store.setHeart(!isMore, piece.key)
            say(.more, if: !isMore && store.isWaiting(.heart(piece.key)))
        }
        deeds.takeDown = {
            store.takeDown(piece.key)
            let isSent = store.isWaiting(.takenDown(piece.key))
            say(.takenDown(piece), if: isSent)
            if isSent, viewed == piece.key { model.back() }
        }
        return deeds
    }

    /// The wall goes on, and nobody looks at another piece any more. Behind a dark screen it stays as it is.
    private func goOn(_ send: () -> Void) {
        if isOff { return screen.say(.screenOff) }
        screen.forgetAnswer()
        if viewed != nil { model.lookAtWall() }
        send()
    }

    /// Only for what the store has taken on: what it cannot send, it says by itself.
    private func say(_ kind: WallAnswer.Kind, if isSent: Bool) {
        if isSent { screen.say(kind) } else { screen.forgetAnswer() }
    }

    func act(_ act: WallLine.Act) {
        switch act {
        case .tryAgain:
            screen.isTrying = true
            store.tryAgain()
        case .failure:
            if isLost { screen.isTrying = true }
            store.notice?.act?()
        case .putBack(let key):
            screen.forgetAnswer()
            // It would turn the screen on.
            store.putBack(key, onTheWall: !isOff)
        case .takeNoteDown: store.takeNoteDown()
        case .dismissMusic: store.dismissMusic()
        case .unlock: model.sheet = .pin
        case .find: model.sheet = .find
        case .settings: if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        case .collection: model.go(to: .collection)
        case .turnOn:
            screen.forgetAnswer()
            store.setScreen(true)
        }
    }

    // MARK: What runs

    /// Everything here ends with the view.
    func work(_ view: some View, isInSight: Bool) -> some View {
        let wanted = wish(isInSight: isInSight)
        let hanging = store.state?.media?.current?.key
        let held = WallFill.held(full: full, viewed: viewed, store.going)
        let known = held.flatMap { store.pieces[$0] }
        return clocks(view)
            .task(id: wanted) { await screen.hang(wanted, model.pictures, isReduced: isReduced) }
            .task(id: Coming(store.going, held, isKnown: known != nil)) {
                await screen.hold(store.going, held, known, model.pictures, hanging: hanging, isReduced: isReduced)
            }
            .task(id: store.link == .fresh && hanging.map { store.pieces[$0] == nil } == true) {
                // A piece that is newer than the lists. The store asks for them once a minute at most.
                while !Task.isCancelled, store.link == .fresh, let key = store.state?.media?.current?.key, store.pieces[key] == nil {
                    await store.refreshLists()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .onChange(of: isOff ? store.state?.config?.quietHours : nil, initial: true) { _, hours in
                screen.darkUntil = hours == nil ? nil : DarkHours.end(store.state?.config, from: Date())
            }
            .onChange(of: isInSight, initial: true) { store.pace = isInSight ? .wall : .screen }
            // What covers the whole screen may count as its end, and the change above is then not told again.
            .onAppear { store.pace = isInSight ? .wall : .screen }
            // Under the wait for the pictures the store goes on asking.
            .onDisappear { if model.ready == nil { store.pace = .none } }
            .sensoryFeedback(.success, trigger: screen.hasArrived) { _, isNew in isNew }
            .onChange(of: WallWords.line(now)) { old, line in
                // What stands on the capsule at rest has to be said. How far a change is, not at every step.
                guard isSpoken, let line, line.short != nil, old?.mark != .wait || line.mark != .wait else { return }
                AccessibilityNotification.Announcement(line.text).post()
            }
    }

    /// What is said for a while only.
    private func clocks(_ view: some View) -> some View {
        view
            .task(id: store.notice?.id) {
                guard let notice = store.notice else { return }
                screen.isTrying = false
                screen.forgetAnswer()
                // Time to find the button also for somebody who only hears it.
                guard await isOver(isSpoken ? 30 : notice.seconds), store.notice?.id == notice.id else { return }
                store.notice = nil
            }
            .task(id: screen.answer) {
                guard let answer = screen.answer, answer.isNew else { return }
                var seconds = 6.0
                switch answer.kind {
                case .takenDown: seconds = 15
                case .tip: seconds = 12
                case .more, .less, .screenOff: break
                }
                if await isOver(seconds) { screen.answerIsOld() }
            }
            .task(id: screen.hasArrived) {
                if screen.hasArrived, await isOver(2.6) { screen.arrivalIsOld() }
            }
            .task(id: store.link) {
                screen.isTrying = false
                screen.isSlow = false
                if store.link == .asking, await isOver(2) { screen.isSlow = true }
            }
            .task(id: screen.isTrying) {
                // The store does not say when it has given up once more.
                if screen.isTrying, await isOver(6) { screen.isTrying = false }
            }
    }

    /// False: it was cancelled.
    private func isOver(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}
