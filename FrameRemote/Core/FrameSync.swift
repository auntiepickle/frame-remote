import Accessibility
import Foundation
import Observation

/// What `FrameSync` needs of the app. The tests have their own.
@MainActor
struct SyncSource {
    var link: @MainActor () -> LinkState
    /// Asks the frame now, and not for what is a minute old.
    var readState: @MainActor () async throws -> Void
    var readLists: @MainActor () async throws -> Void
    /// The soft pictures that the lists promise and the phone does not have, or not as they are now. nil: a frame without the pack, where
    /// nobody can tell.
    var missing: @MainActor () async -> Set<PicturePack.Name>?
    /// Where the pictures come from: so far the frame alone. One try, which goes on where the last one broke off. `begun`: there are new
    /// ones, and they are on their way. Whoever adds a second place asks it here, before the frame.
    var readPictures: @MainActor (_ begun: @escaping @MainActor @Sendable () -> Void) async throws -> Void
    /// What is in sight asks once more for what it lacks, also for what was not there the last time. Returns when that is through.
    var askAgain: @MainActor () async -> Void
    /// Takes away the pictures of pieces that are gone or look different now. Last of all: until then something is seen.
    var tidy: @MainActor () async -> Void
    var tryAgain: @MainActor () -> Void
    /// Nothing else fills the phone meanwhile.
    var holdOthers: @MainActor (Bool) -> Void
    /// What only the owner can mend: the PIN; and for a list that was pulled down, why nothing came.
    var tell: @MainActor (FrameError) -> Void = { _ in }
    /// For VoiceOver.
    var announce: @MainActor (String) -> Void = { _ in }
}

extension SyncSource {
    init(_ store: FrameStore, _ pictures: PictureStore) {
        self.init(link: { store.link }, readState: { try await store.readState() }, readLists: { try await store.readListsNow() },
                  missing: {
                      guard store.can.contains("pack") else { return nil }
                      await pictures.packIsRead()
                      // One that the frame itself cannot read has no picture.
                      let library = await PackLibrary.of(store.pieces.values.filter { $0.error == nil })
                      return library.lacking(in: pictures.soft.pack)
                  },
                  readPictures: { begun in
                      guard store.can.contains("pack") else { return }
                      // Asked with the name of the one that is here: if there is no other, it is over at once.
                      let library = await PackLibrary.of(Array(store.pieces.values))
                      try await pictures.loadPack(for: library, { _, _ in }, show: { _ in begun() })
                  },
                  askAgain: {
                      pictures.forgetMisses()
                      for _ in 0..<50 {
                          guard (try? await Task.sleep(for: .milliseconds(200))) != nil, !pictures.queue.isCalm else { return }
                      }
                  },
                  tidy: { await pictures.keepOnly(store.groups.flatMap { $0.galleries }, store.pieces, can: store.can) },
                  tryAgain: { store.tryAgain() },
                  holdOthers: { isHeld in
                      pictures.isSyncing = isHeld
                      // What is under way for later is dropped.
                      if isHeld { pictures.queue.onUrgent?() }
                  },
                  tell: { store.tell($0) }, announce: { AccessibilityNotification.Announcement($0).post() })
    }
}

/// Brings the phone up to date with its frame, now: the state, the lists, the soft pictures, and what is in sight. Nothing is emptied for
/// it. When the link breaks it goes on by itself.
@MainActor @Observable
final class FrameSync {
    enum Moment: Equatable {
        /// Nobody has asked, or it is over since a while.
        case rest
        case asking
        /// So many new pictures are on their way.
        case getting(Int)
        /// The link broke. It goes on when the frame answers again.
        case broken
        /// So many new ones have come. nil: the frame was asked, and more nobody knows.
        case done(Int?)
        /// The frame is still making the pictures. They come by themselves.
        case later
        case failed
    }

    enum Seconds {
        static let step = 0.5
        /// After a try that came to nothing.
        static let rest = 2.0
        /// So long the frame may take to make its pack.
        static let building = 40.0
        /// So long it goes on after the link broke.
        static let longest = 600.0
        /// So long the result stands there.
        static let result = 10.0
    }

    private(set) var moment = Moment.rest
    private(set) var isRunning = false
    /// When the phone was up to date the last time.
    private(set) var at: Date?
    /// State and lists are here.
    private(set) var hasLists = false
    /// What went wrong with the lists, for whoever pulled at one.
    private(set) var trouble: FrameError?

    @ObservationIgnored private let source: SyncSource
    @ObservationIgnored private let kept: Kept?
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var after: Task<Void, Never>?
    @ObservationIgnored private var seconds = 0.0
    /// Those that were missing at any moment of this run.
    @ObservationIgnored private var wanted: Set<PicturePack.Name> = []
    private nonisolated static let name = "synced"

    init(_ source: SyncSource, kept: Kept? = nil, now: @escaping @MainActor () -> Date = { Date() },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.source = source
        self.kept = kept
        self.now = now
        self.pause = pause
        at = kept?.read(Date.self, FrameSync.name)?.value
    }

    /// A second tap changes nothing while it runs; after a broken link it looks for the frame at once.
    func start() {
        guard !isRunning else {
            if moment == .broken { source.tryAgain() }
            return
        }
        after?.cancel()
        isRunning = true
        moment = .asking
        hasLists = false
        trouble = nil
        wanted = []
        seconds = 0
        source.announce("Syncing")
        source.holdOthers(true)
        work = Task { [weak self] in
            await self?.run()
            guard let self, !Task.isCancelled else { return }
            self.source.holdOthers(false)
            self.work = nil
            self.isRunning = false
            self.letGo()
        }
    }

    /// For a list that is pulled down: until the lists are here, or nobody knows when they will be. The pictures come behind it.
    func pulled() async {
        start()
        while isRunning, !hasLists, moment != .broken { if (try? await pause(.seconds(0.1))) == nil { return } }
        if !hasLists, let trouble, trouble != .pinNeeded { source.tell(trouble) }
    }

    /// Another frame, or this one is forgotten.
    func stop() {
        after?.cancel()
        guard let work else { return }
        work.cancel()
        self.work = nil
        isRunning = false
        source.holdOthers(false)
        moment = .rest
    }

    /// Everything has come in another way: with the first wait.
    func isUpToDate() {
        let date = now()
        at = date
        if let kept { Task.detached { kept.write(date, etag: nil, FrameSync.name) } }
    }

    // MARK: Step by step

    private func run() async {
        while !Task.isCancelled {
            do {
                let result = try await once()
                try Task.checkCancellation()
                if result != .later { isUpToDate() }
                return end(result)
            } catch {
                if Task.isCancelled { return }
                // Another fetch of the pack has taken its turn: once more.
                let problem = error is CancellationError ? FrameError.busy : error as? FrameError ?? .unreadable
                if !hasLists { trouble = problem }
                guard FrameSync.isWorthTrying(problem), seconds < Seconds.longest else {
                    if problem == .pinNeeded { source.tell(problem) }
                    return end(.failed)
                }
                if moment != .broken, problem != .busy {
                    moment = .broken
                    source.announce(SyncWords.broken)
                }
                do {
                    try await wait(Seconds.rest)
                    while source.link() != .fresh {
                        guard seconds < Seconds.longest else { return end(.failed) }
                        try await wait(Seconds.step)
                    }
                } catch {
                    return
                }
            }
        }
    }

    private func once() async throws -> Moment {
        try await source.readState()
        try await source.readLists()
        hasLists = true
        trouble = nil
        // Not before: a frame that answers now and then would make the line flicker.
        if moment == .broken { moment = .asking }
        let missing = await source.missing()
        // Some may have come before the link broke, and they count, too.
        wanted.formUnion(missing ?? [])
        let isMade = try await pictures(missing?.count ?? 0)
        await source.askAgain()
        let left = await source.missing()
        try Task.checkCancellation()
        await source.tidy()
        guard isMade else { return .later }
        return .done(left.map { wanted.subtracting($0).count })
    }

    /// Honours what the frame says when it is still making them. False: it takes too long.
    private func pictures(_ count: Int) async throws -> Bool {
        let end = seconds + Seconds.building
        while true {
            do {
                try await source.readPictures { [weak self] in
                    guard let self, self.isRunning, count > 0, self.moment != .getting(count) else { return }
                    self.moment = .getting(count)
                }
                return true
            } catch let making as PackInTheMaking {
                guard seconds + making.after <= end else { return false }
                try await wait(making.after)
            }
        }
    }

    private func wait(_ time: Double) async throws {
        try await pause(.seconds(time))
        try Task.checkCancellation()
        seconds += time
    }

    private func end(_ result: Moment) {
        moment = result
        source.announce(SyncWords.line(result, at: at, now: now()))
    }

    /// The result stands there once, and then when that was.
    private func letGo() {
        after = Task { [weak self, pause] in
            guard (try? await pause(.seconds(Seconds.result))) != nil, let self, !Task.isCancelled, !self.isRunning else { return }
            self.moment = .rest
        }
    }

    /// It can be different in a moment, without anybody doing something.
    private static func isWorthTrying(_ error: FrameError) -> Bool {
        switch error {
        case .noAnswer, .starting, .busy: return true
        case .pinNeeded, .networkRefused, .unknownName, .notAFrame, .refused, .unreadable: return false
        }
    }
}

/// The line below "Sync".
enum SyncWords {
    static let broken = "The link broke off. It goes on by itself."

    static func line(_ moment: FrameSync.Moment, at: Date?, now: Date) -> String {
        switch moment {
        case .rest: return at.map { "Synced \(ago(now.timeIntervalSince($0)))" } ?? "Gets everything new from the frame"
        case .asking: return "Asking the frame…"
        case .getting(let count): return "Getting \(pictures(count))"
        case .broken: return broken
        case .done(let count):
            guard let count else { return "Synced" }
            return count == 0 ? "Up to date" : pictures(count)
        case .later: return "The frame is still getting the new ones ready."
        case .failed: return "That didn’t work. Try again."
        }
    }

    private static func pictures(_ count: Int) -> String { count == 1 ? "1 new picture" : "\(count.formatted()) new pictures" }

    private static func ago(_ seconds: Double) -> String {
        func some(_ count: Int, _ one: String) -> String { "\(count) \(one)\(count == 1 ? "" : "s") ago" }
        // Less than nothing: the clock was set back.
        if seconds < 60 { return "just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return some(minutes, "minute") }
        if minutes < 24 * 60 { return some(minutes / 60, "hour") }
        return some(minutes / (24 * 60), "day")
    }
}
