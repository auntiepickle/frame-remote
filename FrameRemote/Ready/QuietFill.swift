import Foundation
import SwiftUI

/// After the start, while nobody waits for anything: the pack, if the library has changed, then the sharp tiles that are not on the
/// phone yet, one at a time, and at last the clips, two at a time. Whatever the screen wants goes first, and what is under way for later
/// is dropped for it. It can end at any moment: what is here is here, and the rest is found missing the next time.
@MainActor
final class QuietFill {
    enum Seconds {
        static let look = 0.25
        /// So long the screen must have wanted nothing. A tile asks for its pictures one after the other, with moments between.
        static let calm = 1.0
        /// After a failure, and between two rounds.
        static let rest = 5.0, round = 60.0, longRound = 600.0
        /// How often it looks between two rounds whether the lists have been read again.
        static let watch = 5.0
    }

    /// So many clips come before it looks again whether anybody wants something.
    private static let batch = 8

    private let store: FrameStore
    private let pictures: PictureStore
    private let pause: @MainActor (Duration) async throws -> Void
    private let now: @MainActor () -> Date
    /// The sharp tiles too, and not only the pack.
    private let getsTiles: Bool
    /// Not where nothing may move.
    private let getsClips: Bool
    /// Those that the frame does not have.
    private var without: Set<PictureRef> = []
    private var asked = 0

    init(_ store: FrameStore, _ pictures: PictureStore, getsTiles: Bool = true, getsClips: Bool = true,
         now: @escaping @MainActor () -> Date = { Date() },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.store = store
        self.pictures = pictures
        self.pause = pause
        self.now = now
        self.getsTiles = getsTiles
        self.getsClips = getsClips
    }

    /// For a task that is there only while the app is in front, the link is fresh, and the phone is not in Low Data Mode.
    func run() async {
        guard (try? await calm()) != nil else { return }
        await store.refreshLists()
        let arcade = GamesArcade.of(store)
        if !arcade.isRenewed, store.games.contains(where: { $0.holdsCartridges }) {
            guard (try? await calm()) != nil else { return }
            await arcade.read(store)
        }
        while !Task.isCancelled {
            let isAll = await round()
            guard (try? await rest(isAll ? Seconds.longRound : Seconds.round)) != nil else { return }
        }
    }

    /// Until the next round, which comes sooner when the library has changed: then as soon as the frame has its new pack.
    func rest(_ seconds: Double) async throws {
        var past = 0.0, end = seconds, seen = store.listsAt
        if let wait = await packWait() { end = min(end, wait) }
        while past < end {
            try await pause(.seconds(Seconds.watch))
            past += Seconds.watch
            guard store.listsAt != seen else { continue }
            seen = store.listsAt
            if let wait = await packWait() { end = min(end, past + wait) }
        }
    }

    private func packWait() async -> Double? {
        guard store.can.contains("pack"), store.listsAt != nil else { return nil }
        // Not at once again after a try that came to nothing.
        return await pictures.packWait(for: PackLibrary.of(Array(store.pieces.values))).map { max($0, Seconds.round) }
    }

    /// Whether nothing is missing now but what the frame is still drawing.
    func round() async -> Bool {
        if asked != pictures.soft.asked {
            asked = pictures.soft.asked
            without = []
        }
        var isAll = await pack()
        guard getsTiles else { return isAll }
        var failures = 0
        for ref in ReadyPlan(store).all(can: store.can) where !without.contains(ref) {
            if Task.isCancelled || failures > 2 { return false }
            if pictures.isBeingDrawn(ref, now: now()) { continue }
            if await pictures.isKept(ref) { continue }
            do {
                _ = try await quietly { [pictures] in try await pictures.fetch(ref) }
                failures = 0
            } catch is CancellationError {
                return false
            } catch where QuietFill.isLastWord(error) {
                without.insert(ref)
            } catch {
                isAll = false
                failures += 1
                guard (try? await pause(.seconds(Seconds.rest))) != nil else { return false }
            }
        }
        guard await clips() else { return false }
        return isAll
    }

    /// False: some are still to come.
    private func clips() async -> Bool {
        let shelf = pictures.moving
        guard getsClips, store.can.contains("clips"), !ProcessInfo.processInfo.isLowPowerModeEnabled else { return true }
        if !shelf.isRenewed {
            guard await shelf.refresh() else { return false }
        }
        var rest = await shelf.missing(ClipPlan.order(shelf.list, ReadyPlan(store).all(can: store.can)))
        // Those that failed. Each gets a second try alone, when all others are through: one bad one must not stop them.
        var again: [ClipRef] = [], misses = 0
        do {
            while !rest.isEmpty {
                let some = Array(rest.prefix(QuietFill.batch))
                let failed = try await quietly { try await shelf.fetch(all: some) }
                rest.removeFirst(some.count)
                again += failed
                misses = failed.count == some.count ? misses + 1 : 0
                // That is the link.
                if misses > 1 { return false }
                if !failed.isEmpty { try await pause(.seconds(Seconds.rest)) }
            }
            var isAll = true
            misses = 0
            for ref in again {
                guard try await !quietly({ try await shelf.fetch(all: [ref]) }).isEmpty else {
                    misses = 0
                    continue
                }
                shelf.strike(ref)
                isAll = false
                misses += 1
                if misses > 2 { return false }
                try await pause(.seconds(Seconds.rest))
            }
            return isAll
        } catch {
            return false
        }
    }

    private static func isLastWord(_ error: any Error) -> Bool {
        if case .refused? = error as? FrameError { return true }
        return error is PictureError
    }

    /// False: it has not come.
    private func pack() async -> Bool {
        guard store.can.contains("pack"), store.listsAt != nil else { return true }
        let library = await PackLibrary.of(Array(store.pieces.values))
        guard await pictures.needsPack(for: library) else { return true }
        for _ in 0..<3 {
            do {
                try await quietly { [pictures] in try await pictures.loadPack(for: library) { _, _ in } }
                return true
            } catch is CancellationError {
                return false
            } catch {
                let wait = (error as? PackInTheMaking)?.after ?? Seconds.rest
                guard (try? await pause(.seconds(wait))) != nil else { return false }
            }
        }
        return false
    }

    /// Does the work when the screen wants nothing, and once more when it was dropped for the screen. Throws a CancellationError only when
    /// the whole is over.
    func quietly<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        while true {
            try await calm()
            let task = Task { try await work() }
            pictures.queue.onUrgent = { task.cancel() }
            store.onSending = { task.cancel() }
            defer {
                pictures.queue.onUrgent = nil
                store.onSending = nil
            }
            do {
                return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            } catch {
                try Task.checkCancellation()
                guard error is CancellationError else { throw error }
            }
        }
    }

    private func calm() async throws {
        var since = 0.0
        while since < Seconds.calm {
            try await pause(.seconds(Seconds.look))
            // What was sent to the wall is waited for, too.
            since = pictures.queue.isCalm && !pictures.isSyncing && !store.isSending && store.going == nil ? since + Seconds.look : 0
        }
    }
}

extension View {
    /// Runs `QuietFill` whenever it may.
    func fillsQuietly(_ store: FrameStore) -> some View { modifier(FillsQuietly(store: store)) }
}

private struct FillsQuietly: ViewModifier {
    let store: FrameStore
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages

    func body(content: Content) -> some View {
        content.background {
            // Apart, so that nothing else is made anew with it.
            Color.clear.task(id: [phase == .active && store.link == .fresh && !model.isConstrained, model.isExpensive,
                                     isReduced || !playsImages]) {
                guard phase == .active, store.link == .fresh, !model.isConstrained else { return }
                await QuietFill(store, model.pictures, getsTiles: !model.isExpensive, getsClips: !isReduced && playsImages).run()
            }
        }
    }
}
