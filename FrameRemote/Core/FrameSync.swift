import Accessibility
import Foundation
import Observation

/// One picture that is asked for by itself.
struct SyncPiece: Equatable, Sendable {
    enum Answer: Equatable, Sendable {
        case came
        /// The frame is drawing it.
        case beingMade
        /// The frame has none.
        case unknown
    }

    var name: PicturePack.Name
    var ref: PictureRef
}

/// What `FrameSync` needs of the app. The tests have their own.
@MainActor
struct SyncSource {
    var link: @MainActor () -> LinkState
    /// Asks the frame now, and not for what is a minute old.
    var readState: @MainActor () async throws -> Void
    var readLists: @MainActor () async throws -> Void
    /// The pieces of which the phone has no picture as they are now, neither out of the pack nor by itself. nil: a frame without the pack,
    /// where nobody can tell.
    var missing: @MainActor () async -> Set<PicturePack.Name>?
    /// Where the pictures come from: so far the frame alone. One try, which goes on where the last one broke off. `begun`: there are new
    /// ones, and they are on their way. Whoever adds a second place asks it here, before the frame.
    var readPictures: @MainActor (_ begun: @escaping @MainActor @Sendable () -> Void) async throws -> Void
    /// Those of the pieces that are on the frame now.
    var present: @MainActor (Set<PicturePack.Name>) async -> Set<PicturePack.Name>
    /// These pieces, the newest first. The frame makes its pack anew only some minutes after a change, and until then sends the old one: so
    /// a new picture is asked for by itself.
    var newest: @MainActor (Set<PicturePack.Name>) async -> [SyncPiece]
    var one: @MainActor (SyncPiece) async throws -> SyncPiece.Answer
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
                      let pieces = store.pieces.values.filter { $0.error == nil }
                      let lacking = await PackLibrary.of(pieces).lacking(in: pictures.soft.pack)
                      guard !lacking.isEmpty else { return [] }
                      let found = await PackLibrary.pieces(lacking, of: pieces)
                      let kept = await pictures.areKept(found.map { $0.piece.tile })
                      return Set(found.filter { !kept.contains($0.piece.tile) }.map { $0.name })
                  },
                  readPictures: { begun in
                      guard store.can.contains("pack") else { return }
                      // Asked with the name of the one that is here: if there is no other, it is over at once.
                      let library = await PackLibrary.of(Array(store.pieces.values))
                      try await pictures.loadPack(for: library, { _, _ in }, show: { _ in begun() })
                  },
                  present: { names in Set(await PackLibrary.pieces(names, of: Array(store.pieces.values)).map { $0.name }) },
                  newest: { names in
                      await PackLibrary.pieces(names, of: Array(store.pieces.values)).map { SyncPiece(name: $0.name, ref: $0.piece.tile) }
                  },
                  one: { piece in
                      do {
                          return try await pictures.fetch(piece.ref) ? .came : .beingMade
                      } catch let error as FrameError {
                          switch error {
                          case .refused, .notAFrame, .unreadable: return .unknown
                          default: throw error
                          }
                      } catch is PictureError {
                          return .unknown
                      }
                  },
                  askAgain: {
                      pictures.soft.askAgain()
                      // What moves, too. Without an answer it stays as it was, and that is no failure of the rest.
                      await pictures.moving.refresh()
                      for _ in 0..<50 {
                          guard (try? await Task.sleep(for: .milliseconds(200))) != nil, !pictures.queue.isCalm else { return }
                      }
                  },
                  tidy: { await pictures.keepOnly(store.groups.flatMap { $0.galleries }, store.pieces, can: store.can) },
                  tryAgain: { store.tryAgain() },
                  holdOthers: { isHeld in
                      pictures.isSyncing = isHeld
                      // What is under way for later is dropped.
                      guard isHeld else { return }
                      pictures.queue.onUrgent?()
                      pictures.queue.dropClips()
                      pictures.forgetMisses()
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
        /// So many new ones have come. nil: the frame was asked, and more nobody knows. `making`: so many the frame is still making, as it
        /// said; `more`: so many have not been asked for yet. Both come by themselves.
        case done(Int?, making: Int, more: Int)
        /// nil: nobody can say why.
        case failed(FrameError?)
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
        /// How often it looks, without asking the frame, whether those have come that were still being made.
        static let look = 60.0
        /// So long all pictures may take that are asked for one by one. So many are at most.
        static let singles = 30.0
        static let most = 20
        /// Of a piece that has none after this time there never will be one, and nobody has to be told of it.
        static let making = 3600.0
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
    /// The frame says that there is no picture of these.
    @ObservationIgnored private var without: Set<PicturePack.Name> = []
    /// The frame says that it is making these.
    @ObservationIgnored private var made: Set<PicturePack.Name> = []
    /// When this run has read the lists: what came to the frame later nobody has asked for.
    @ObservationIgnored private var askedAt: Date?
    /// Since when a piece is known to be without its picture.
    @ObservationIgnored private var since: [PicturePack.Name: Date]
    private nonisolated static let name = "synced", waits = "syncWaits"

    init(_ source: SyncSource, kept: Kept? = nil, now: @escaping @MainActor () -> Date = { Date() },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.source = source
        self.kept = kept
        self.now = now
        self.pause = pause
        since = kept?.read([PicturePack.Name: Date].self, FrameSync.waits)?.value ?? [:]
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
        without = []
        made = []
        askedAt = nil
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
    func isUpToDate() { isUpToDate(since: now()) }

    private func isUpToDate(since date: Date) {
        at = date
        if let kept { Task.detached { kept.write(date, etag: nil, FrameSync.name) } }
    }

    // MARK: Step by step

    private func run() async {
        while !Task.isCancelled {
            do {
                let result = try await once()
                try Task.checkCancellation()
                if case .done(_, making: 0, more: 0) = result { isUpToDate(since: askedAt ?? now()) }
                return end(result)
            } catch {
                if Task.isCancelled { return }
                // Another fetch of the pack has taken its turn: once more.
                let problem = error is CancellationError ? FrameError.busy : error as? FrameError ?? .unreadable
                if !hasLists { trouble = problem }
                guard FrameSync.isWorthTrying(problem), seconds < Seconds.longest else { return giveUp(problem) }
                if moment != .broken, problem != .busy {
                    moment = .broken
                    source.announce(SyncWords.broken)
                }
                do {
                    try await wait(Seconds.rest)
                    while source.link() != .fresh {
                        // The frame answers, or could, and somebody has to do something first.
                        if let problem = FrameSync.problem(source.link()) { return giveUp(problem) }
                        guard seconds < Seconds.longest else { return giveUp(problem) }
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
        let date = now()
        try await source.readLists()
        askedAt = date
        hasLists = true
        trouble = nil
        // Not before: a frame that answers now and then would make the line flicker.
        if moment == .broken { moment = .asking }
        let missing = await source.missing()
        // Some may have come before the link broke, and they count, too.
        wanted.formUnion(missing ?? [])
        // Whether the frame has a new pack or not, and however long it takes to make one: what is lacking then is asked for by itself.
        try await pictures(missing?.count ?? 0)
        try await singles(await source.missing() ?? [])
        await source.askAgain()
        let left = await source.missing(), stillThere = await source.present(wanted)
        try Task.checkCancellation()
        await source.tidy()
        guard let left else { return .done(nil, making: 0, more: 0) }
        return done(stillThere.subtracting(left).count, left)
    }

    /// One after the other, the newest first.
    private func singles(_ names: Set<PicturePack.Name>) async throws {
        guard !names.isEmpty else { return }
        let all = await source.newest(names), end = now().addingTimeInterval(Seconds.singles)
        for piece in all.prefix(Seconds.most) where now() < end {
            try Task.checkCancellation()
            switch try await source.one(piece) {
            case .came: getting(names.count)
            case .beingMade: made.insert(piece.name)
            case .unknown: without.insert(piece.name)
            }
        }
    }

    private func done(_ count: Int, _ left: Set<PicturePack.Name>) -> Moment {
        let waiting = waited(left), making = waiting.intersection(made).count
        return .done(count, making: making, more: waiting.count - making)
    }

    /// Those of them that are still to come. One that lacks its picture for an hour will not get it.
    private func waited(_ left: Set<PicturePack.Name>) -> Set<PicturePack.Name> {
        let date = now(), before = since
        since = Dictionary(uniqueKeysWithValues: left.map { ($0, before[$0] ?? date) })
        if since != before, let kept {
            let since = self.since
            Task.detached { kept.write(since, etag: nil, FrameSync.waits) }
        }
        return left.subtracting(without).filter { abs(date.timeIntervalSince(since[$0] ?? date)) < Seconds.making }
    }

    private func getting(_ count: Int) {
        if isRunning, count > 0, moment != .getting(count) { moment = .getting(count) }
    }

    /// Honours what the frame says when it is still making them, but not for ever.
    private func pictures(_ count: Int) async throws {
        let end = seconds + Seconds.building
        while true {
            do {
                return try await source.readPictures { [weak self] in self?.getting(count) }
            } catch let making as PackInTheMaking {
                guard seconds + making.after <= end else { return }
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

    private func giveUp(_ problem: FrameError) {
        if problem == .pinNeeded { source.tell(problem) }
        if !hasLists { trouble = problem }
        end(.failed(problem))
    }

    /// Why it is of no use to wait for this link. nil: it may come back by itself.
    private static func problem(_ link: LinkState) -> FrameError? {
        switch link {
        case .pinNeeded: return .pinNeeded
        case .networkRefused: return .networkRefused
        case .unknownName: return .unknownName
        case .asking, .fresh, .silent, .starting: return nil
        }
    }

    /// The result stands there once, and then when that was. While the frame is still making some, that is what stands there.
    private func letGo() {
        if case .done(_, let making, let more) = moment, making + more > 0 { return lookLater() }
        after = Task { [weak self, pause] in
            guard (try? await pause(.seconds(Seconds.result))) != nil, let self, !Task.isCancelled, !self.isRunning else { return }
            self.moment = .rest
        }
    }

    private func lookLater() {
        after = Task { [weak self, pause] in
            while (try? await pause(.seconds(Seconds.look))) != nil, let self, !Task.isCancelled, !self.isRunning {
                let left = await self.source.missing() ?? []
                guard !Task.isCancelled, !self.isRunning else { return }
                let new = self.done(0, left)
                if new == .done(0, making: 0, more: 0) {
                    // The frame has not been asked again.
                    self.isUpToDate(since: self.askedAt ?? self.now())
                    self.moment = .rest
                    return
                }
                if self.moment != new { self.moment = new }
            }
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
        case .done(let count, let making, let more):
            guard let count else { return "Synced" }
            return done(count, making, more)
        case .failed(let problem):
            switch problem {
            case .pinNeeded: return "Your frame asks for its PIN."
            case .networkRefused: return "Allow Local Network in Settings."
            case .unknownName: return "Your frame does not accept this address yet."
            default: return "That didn’t work. Try again."
            }
        }
    }

    private static func done(_ count: Int, _ making: Int, _ more: Int) -> String {
        func some(_ count: Int) -> String { count == 1 ? "1 picture" : "\(count.formatted()) pictures" }
        var parts: [String] = []
        if count > 0 { parts.append(pictures(count)) }
        // Whatever stands first says of what it speaks.
        if making > 0 { parts.append("\(parts.isEmpty ? some(making) : making.formatted()) still being made") }
        if more > 0 { parts.append(parts.isEmpty ? "\(some(more)) still to come" : "\(more.formatted()) more to come") }
        return parts.isEmpty ? "Up to date" : parts.joined(separator: ", ")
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
