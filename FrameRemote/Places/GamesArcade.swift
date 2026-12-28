import Foundation
import Observation

/// The frame's cartridges, as far as the page has read them, and which of them plays.
@MainActor @Observable
final class GamesArcade {
    /// nil: not read yet.
    private(set) var cartridges: [Cartridge]?
    private(set) var hasFailed = false
    private(set) var now: ArcadeNow?
    private(set) var heardAt: Date?
    /// The last one that was picked here.
    private(set) var picked: Cartridge?
    /// Counted up when the list has to be read once more.
    private(set) var tries = 0
    /// An id that the list does not have, and for which it has been read again.
    @ObservationIgnored private var strange: String?

    private static var all: [UUID: GamesArcade] = [:]
    private nonisolated static let name = "cartridges"
    @ObservationIgnored private let kept: Kept?
    /// The list is from this start of the app, and not from the phone.
    @ObservationIgnored private(set) var isRenewed = false

    /// Begins with the list that `kept` has. Its ids may be old, and the store finds the new one by the name.
    init(kept: Kept? = nil) {
        self.kept = kept
        cartridges = kept?.read([Cartridge].self, GamesArcade.name)?.value
    }

    /// One for each frame: what has been read once is there when the page opens, and is read again behind it.
    static func of(_ store: FrameStore) -> GamesArcade {
        let id = store.record.id
        if let known = all[id] { return known }
        let new = GamesArcade(kept: Kept(frame: id))
        all[id] = new
        return new
    }

    static func forget(_ frame: UUID) { all[frame] = nil }

    /// The page opens. What became of a pick from before is no longer worth a word.
    func opens(_ store: FrameStore) {
        if !moment(store).isPicking { picked = nil }
    }

    func moment(_ store: FrameStore) -> GamesNow {
        GamesNow(link: store.link, isOff: store.isScreenOff, current: store.state?.media?.current, stateAt: store.stateAt,
                 going: store.going, arcade: now, arcadeAt: heardAt, picked: picked)
    }

    func play(_ cartridge: Cartridge, _ store: FrameStore) {
        // The second half of a double tap.
        if moment(store).step(of: cartridge) == .asking { return }
        picked = cartridge
        // What became of the last pick is no longer worth a word.
        if now?.asked?.state == "failed" { now?.asked = nil }
        store.play(cartridge) { [weak self] now in self?.heard(now) }
    }

    func readAgain() { tries += 1 }

    /// The list was pulled down.
    func refresh(_ store: FrameStore) async {
        await store.refreshLists(now: true)
        // On a frame without cartridges there is nothing to be read.
        if cartridges != nil || hasFailed { await read(store) }
    }

    func read(_ store: FrameStore) async {
        hasFailed = false
        do {
            let all = try await store.api().arcade()
            if Task.isCancelled { return }
            isRenewed = true
            if cartridges != all.cartridges {
                cartridges = all.cartridges
                keep(all.cartridges)
            }
            heard(all.now)
        } catch {
            if Task.isCancelled { return }
            hasFailed = true
            // The PIN was changed on the frame. The store finds that out by its own reads alone, and then asks for it.
            if (error as? FrameError) == .pinNeeded { await store.refreshLists(now: true) }
        }
    }

    private func keep(_ cartridges: [Cartridge]) {
        guard let kept else { return }
        Task.detached { kept.write(cartridges, etag: nil, GamesArcade.name) }
    }

    /// The arcade goes from one cartridge to the next by itself, and other phones pick, too.
    func watch(_ store: FrameStore) async {
        while !Task.isCancelled {
            let isNew = heardAt.map { $0.timeIntervalSinceNow > -1 } ?? false
            // While one is on its way that was picked here, `play` hears of it.
            if !isNew, !moment(store).isPicking, let new = try? await store.api().arcadeNow(), !Task.isCancelled { heard(new) }
            let games = moment(store)
            guard games.isCabinet || games.isComing || games.isPicking else { return }
            guard (try? await Task.sleep(for: .seconds(games.isComing ? 2 : 10))) != nil else { return }
        }
    }

    private func heard(_ new: ArcadeNow) {
        now = new
        heardAt = Date()
        // After the frame has started again they all have other ids.
        guard let id = new.asked?.id ?? new.playing, id != strange,
              cartridges?.contains(where: { $0.cartridgeID == id }) == false else { return }
        strange = id
        tries += 1
    }
}
