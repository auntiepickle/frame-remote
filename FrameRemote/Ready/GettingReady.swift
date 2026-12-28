import CoreGraphics
import Foundation
import Observation

/// What `GettingReady` needs of the app. The tests have their own.
@MainActor
struct ReadySource {
    var link: @MainActor () -> LinkState
    var can: @MainActor () -> Set<String>
    /// The galleries are there; and the library too.
    var hasGalleries: @MainActor () -> Bool
    var hasLists: @MainActor () -> Bool
    var readLists: @MainActor () async -> Void
    /// The cartridges, which the page of games asks for when it opens.
    var readGames: @MainActor () async -> Void
    var plan: @MainActor () -> ReadyPlan
    /// One try, which goes on where the last one broke off. Tells how many bytes are there, and how many it will be; and shows the pictures
    /// as they come.
    var readPack: @MainActor (_ tell: @escaping @MainActor @Sendable (Int, Int) -> Void,
                              _ show: @escaping @MainActor @Sendable (PackNews) -> Void) async throws -> Void
    /// One picture into memory. Returns how many bytes the frame has sent for it.
    var load: @MainActor (PictureRef) async throws -> Int
    /// Asks for the state at once, at every address.
    var tryAgain: @MainActor () -> Void
    /// All soft pictures that the phone has.
    var kept: @MainActor () -> PackNews = { PackNews() }
    /// The picture of what hangs now, by the last state.
    var hung: @MainActor () -> PictureRef? = { nil }
    /// This one from memory, and whether it is more than the soft one. Never the card that stands for one that is still being drawn.
    var here: @MainActor (PictureRef) -> (image: CGImage, isSharp: Bool)? = { _ in nil }
    /// The same piece from the phone's folder, without asking the frame.
    var onPhone: @MainActor (PictureRef) async -> CGImage? = { _ in nil }
}

extension ReadySource {
    init(_ store: FrameStore, _ pictures: PictureStore) {
        self.init(link: { store.link }, can: { store.can }, hasGalleries: { !store.groups.isEmpty }, hasLists: { store.listsAt != nil },
                  readLists: { await store.refreshLists() },
                  readGames: {
                      if store.games.contains(where: { $0.holdsCartridges }) { await GamesArcade.of(store).read(store) }
                  },
                  plan: { ReadyPlan(store) },
                  readPack: { tell, show in
                      let library = await PackLibrary.of(Array(store.pieces.values))
                      // An earlier start may have fetched it. One that lacks something is renewed now, and not in a few minutes.
                      guard await pictures.packWait(for: library) != nil else { return }
                      try await pictures.loadPack(for: library, tell, show: show)
                  },
                  load: { ref in
                      let before = pictures.received
                      _ = try await pictures.load(ref, isUrgent: true)
                      return pictures.received - before
                  },
                  tryAgain: { store.tryAgain() },
                  kept: {
                      let records = pictures.soft.pack.records.map { PackNews.Record(name: $0.key, data: $0.value.data) }
                      return PackNews(total: records.count, have: records.count, records: records)
                  },
                  hung: { store.state?.media?.current.map { PictureRef.tile($0.key, t: PictureRef.stamp($0.mtime)) } },
                  here: { ref in
                      if pictures.pendingFor(ref) == nil, let image = pictures.exact(ref)?.cgImage { return (image: image, isSharp: true) }
                      guard let image = pictures.softened(ref)?.cgImage else { return nil }
                      return (image: image, isSharp: false)
                  },
                  onPhone: { ref in
                      // As it hung there the last time, or else as the lists show it.
                      if let key = ref.piece, let wall = await pictures.kept(.wall(key, stamp: "", width: nil)) { return wall.cgImage }
                      return await pictures.kept(ref)?.cgImage
                  })
    }
}

/// The one time that somebody waits: between "Yes, that is my frame" and the wall everything is fetched without which the app would have
/// empty fields. First the lists, then the soft pictures of all pieces, then the sharp ones of what is seen first. One after the other:
/// on the frame's link two at once are no faster than one.
///
/// Time counts only while the app is in front and nothing lies over the page. What broke off goes on where it was. It is never the last
/// word: whoever has waited long enough can open the app, and the rest comes behind.
@MainActor @Observable
final class GettingReady {
    enum Seconds {
        static let step = 0.2
        /// A page that comes and goes at once looks like a mistake.
        static let least = 0.8
        /// Then "Open now" is there, if the lists and the soft pictures are.
        static let long = 12.0
        /// So long nothing has come: then one can open the app in any case, or try again.
        static let stuck = 15.0
        /// After a try that came to nothing.
        static let rest = 1.0
        /// When something is wrong that nobody knows.
        static let tries = 5
        /// While the frame is still making the pack and does not say when to ask again; and how long it is waited for in all.
        static let busy = 3.0
        static let building = 40.0
        /// However it goes on: then one can open the app.
        static let held = 45.0
        /// The pictures of a frame that cannot send them in one answer. It draws three to five a second, and has hundreds.
        static let old = 20.0
        /// The one large picture may keep the others waiting for so long at most. It would come anyway with the sharp ones, only later.
        static let picture = 3.0
        /// Between two changes of a number that runs.
        static let words = 0.3
    }

    /// How far it is, for the one line below the title.
    enum Stage: Equatable {
        case finding
        /// So many pieces are on the frame.
        case library(Int)
        case coming(Int, of: Int)
        /// The soft ones are here, and the first sharp ones come.
        case sharp(Int, of: Int)

        /// It says the same, with another number.
        func isLike(_ other: Stage) -> Bool {
            switch (self, other) {
            case (.finding, .finding), (.library, .library), (.coming, .coming), (.sharp, .sharp): return true
            default: return false
            }
        }
    }

    /// What hangs on the frame: from the page before, from the phone, or from the frame. nil: nobody has it yet.
    private(set) var picture: CGImage?
    /// The page before has shown it, with the words below it.
    let followsQuestion: Bool
    /// The others, as they come.
    let wall = ReadyWall()
    /// As it is shown: a number does not change more often than somebody can read.
    private(set) var stage = Stage.finding
    private(set) var progress = ReadyProgress()
    private(set) var isDone = false
    /// The last try has failed, and nothing has come since.
    private(set) var isLost = false
    /// The frame is still making the pack.
    private(set) var isBuilding = false
    /// It has taken long already before the first answer, and one may go.
    var isHeldUp = false
    /// Lists and soft pictures are there.
    private(set) var hasEnough = false
    /// The pack has come, or the phone lacked nothing of it: it is up to date.
    private(set) var hasPack = false
    private(set) var seconds = 0.0
    /// Since something came the last time.
    private(set) var quiet = 0.0
    /// False while iOS or the page for the PIN lies over it, or the app is away.
    @ObservationIgnored var isInFront = true

    private(set) var link = LinkState.asking
    @ObservationIgnored private let source: ReadySource
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var hasGames = false
    @ObservationIgnored private var hasSoft = false
    @ObservationIgnored private var buildingSince: Double?
    /// When the pictures that come one by one have had their time. Then it is over, also if one of them still hangs in the link.
    @ObservationIgnored private var end: Double?
    /// Counted up with every new begin: what an older one still brings is not told.
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var truth = Stage.finding
    @ObservationIgnored private var saidAt = 0.0
    /// Which piece `picture` shows sharply.
    @ObservationIgnored private var shown: PictureRef?
    /// It is only the soft one, and gives way to the sharp one.
    @ObservationIgnored private var isSoft = false
    @ObservationIgnored private var isSoftening = false
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var askedAt: Double?

    init(_ source: ReadySource, picture: CGImage? = nil,
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.source = source
        self.picture = picture
        followsQuestion = picture != nil
        self.pause = pause
    }

    var canOpen: Bool { hasEnough && seconds >= Seconds.long }
    var isStuck: Bool { quiet >= Seconds.stuck }
    /// Not all is there, and nobody is held here for ever.
    var mayLeave: Bool { isStuck || isHeldUp || seconds >= Seconds.held || (isBuilding && seconds >= Seconds.long) }

    /// Until it is done or the page is gone. A second call goes on.
    func run() async {
        begin()
        defer { stop() }
        while !Task.isCancelled {
            if isDone, seconds >= Seconds.least { return }
            do { try await pause(.seconds(Seconds.step)) } catch { return }
            let new = source.link()
            if new != link { link = new }
            guard isInFront else { continue }
            seconds += Seconds.step
            quiet = isDone || isBuilding ? 0 : quiet + Seconds.step
            if progress.lists.done == 0, source.hasGalleries() {
                // The shorter of the two lists.
                progress.lists.done = progress.lists.expected * 0.28
                came()
            }
            if let end, seconds >= end, !isDone { finish() }
            look()
            say()
        }
    }

    /// Before the frame has answered: what hung there the last time, if the phone has a picture of it.
    func showWhatIsHere() async {
        guard picture == nil, let ref = source.hung(), let image = await source.onPhone(ref), picture == nil || isSoft else { return }
        picture = image
        isSoft = false
        shown = ref
    }

    func tryAgain() {
        quiet = 0
        source.tryAgain()
        begin()
    }

    private func begin() {
        guard !isDone else { return }
        stop()
        let mine = round
        work = Task { [weak self] in await self?.load(mine) }
    }

    private func stop() {
        round += 1
        work?.cancel()
        work = nil
        asking?.cancel()
        asking = nil
    }

    // MARK: What is fetched

    private func load(_ mine: Int) async {
        do {
            if source.hasLists() {
                try await lists()
                try await answer()
                askForPicture(mine)
            } else {
                // The lists are on their way already.
                try await answer()
                askForPicture(mine)
                try await lists()
            }
            try await waitForPicture()
            if !hasSoft {
                if source.can().contains("pack") {
                    if try await pack(mine) { hasPack = true } else { try await small() }
                } else {
                    try await small()
                }
                hasSoft = true
            }
            if Task.isCancelled { return }
            progress.soft.end()
            hasEnough = true
            allAreHere()
            came()
            // An older frame has one time for all of it. With the soft ones there, nobody has to wait for the rest for ever.
            end = end ?? seconds + Seconds.old
            if !hasGames {
                // The page of games tries again by itself.
                await source.readGames()
                try Task.checkCancellation()
                hasGames = true
                came()
            }
            try await sharp()
            try Task.checkCancellation()
            finish()
        } catch {
            // Cancelled: somebody begins anew, or nobody waits any more.
        }
    }

    private func finish() {
        progress.end()
        isDone = true
    }

    private func lists() async throws {
        while !source.hasLists() {
            try await answer()
            await source.readLists()
            try Task.checkCancellation()
            if source.hasLists() { break }
            isLost = source.link() != .pinNeeded
            try await wait(Seconds.rest)
        }
        progress.lists.done = progress.lists.expected
        let plan = source.plan(), count = Double(plan.pieces.count)
        if !hasSoft { progress.soft.expected = max(1000, count * ReadyProgress.softBytes) }
        progress.sharp.expected = min(Double(ReadyProgress.sharpBytes), Double(plan.first.count) * ReadyProgress.tileBytes)
        if truth == .finding, !plan.pieces.isEmpty { truth = .library(plan.pieces.count) }
        came()
    }

    /// False: there is none to be had now, and the pictures have to come one by one.
    private func pack(_ mine: Int) async throws -> Bool {
        var refusals = 0
        defer { if mine == round { isBuilding = false } }
        while true {
            try await answer()
            do {
                try await source.readPack({ [weak self] have, size in self?.packGrew(have, size, mine) },
                                          { [weak self] news in self?.packShows(news, mine) })
                return true
            } catch let making as PackInTheMaking {
                try Task.checkCancellation()
                if try await !waitsForTheFrame(making.after) { return false }
            } catch let error as FrameError {
                try Task.checkCancellation()
                switch error {
                case .busy, .starting:
                    if try await !waitsForTheFrame(Seconds.busy) { return false }
                case .refused, .notAFrame, .unreadable:
                    refusals += 1
                    if refusals >= 2 { return false }
                    try await wait(Seconds.rest)
                case .pinNeeded:
                    // The link says so, and goes on when it is there.
                    try await wait(Seconds.rest)
                case .noAnswer, .networkRefused, .unknownName:
                    isLost = true
                    try await wait(Seconds.rest)
                }
            } catch {
                try Task.checkCancellation()
                refusals += 1
                if refusals >= Seconds.tries { return false }
                try await wait(Seconds.rest)
            }
        }
    }

    /// False: it has been waited long enough.
    private func waitsForTheFrame(_ after: Double) async throws -> Bool {
        let since = buildingSince ?? seconds
        buildingSince = since
        let left = since + Seconds.building - seconds
        guard left > 0.1 else { return false }
        isLost = false
        isBuilding = true
        try await wait(min(after, left))
        return true
    }

    private func packGrew(_ have: Int, _ size: Int, _ mine: Int) {
        guard mine == round else { return }
        isBuilding = false
        let isMore = Double(have) > progress.soft.done
        progress.soft.expected = Double(size)
        progress.soft.done = Double(have)
        if isMore { came() }
    }

    private func packShows(_ news: PackNews, _ mine: Int) {
        guard mine == round, news.total > 0 else { return }
        if case .coming(let have, let total) = truth, total == news.total {
            // After a break the first ones may come once more.
            truth = .coming(max(have, news.have), of: total)
        } else {
            truth = .coming(news.have, of: news.total)
        }
        wall.hung = source.hung()?.piece
        if picture == nil, let name = wall.hungName, let record = news.records.first(where: { $0.name == name }) {
            soften { await PictureReader.still(record.data, longest: 96) }
        }
        wall.take(news)
    }

    private func allAreHere() {
        switch truth {
        case .coming(let have, let total):
            truth = .sharp(have, of: total)
        case .finding, .library:
            // Nothing had to come: the phone had them.
            let kept = source.kept()
            guard kept.total > 0 else { return }
            wall.hung = source.hung()?.piece
            wall.take(kept)
            truth = .sharp(kept.total, of: kept.total)
        case .sharp:
            break
        }
    }

    private func small() async throws {
        let refs = source.plan().small, end = seconds + Seconds.old
        self.end = end
        progress.soft.expected = Double(refs.count) * ReadyProgress.smallBytes
        progress.soft.done = 0
        wall.hung = source.hung()?.piece
        var have = 0
        for ref in refs {
            guard seconds < end else { return }
            if try await one(ref, until: end) != nil {
                progress.soft.done += ReadyProgress.smallBytes
                have += 1
                truth = .coming(have, of: refs.count)
                if let image = source.here(ref)?.image { wall.add(image, of: ref.piece) }
                came()
            } else {
                progress.soft.expected -= ReadyProgress.smallBytes
            }
        }
    }

    private func sharp() async throws {
        let refs = source.plan().first, end = self.end ?? seconds + Seconds.old
        self.end = end
        progress.sharp.expected = min(Double(ReadyProgress.sharpBytes), Double(refs.count) * ReadyProgress.tileBytes)
        progress.sharp.done = 0
        var bytes = 0
        for ref in refs {
            guard bytes < ReadyProgress.sharpBytes, seconds < end else { return }
            if let new = try await one(ref, until: end) {
                bytes += new
                progress.sharp.done += ReadyProgress.tileBytes
                came()
            } else {
                progress.sharp.expected -= ReadyProgress.tileBytes
            }
        }
    }

    /// How many bytes came. nil: the frame does not have it, or it does not get through.
    private func one(_ ref: PictureRef, until end: Double) async throws -> Int? {
        for _ in 0..<3 where seconds < end {
            try await answer(until: end)
            do {
                return try await source.load(ref)
            } catch {
                try Task.checkCancellation()
                guard (error as? FrameError) == .noAnswer else { return nil }
                isLost = true
                try await wait(Seconds.rest)
            }
        }
        return nil
    }

    // MARK: The large picture

    /// One request, before the pack: beside it, it would take twice as long.
    private func askForPicture(_ mine: Int) {
        look()
        guard askedAt == nil, let ref = source.hung(), ref != shown else { return }
        askedAt = seconds
        asking = Task { [weak self, source] in
            _ = try? await source.load(ref)
            guard let self, mine == self.round else { return }
            self.look()
            self.asking = nil
        }
    }

    private func waitForPicture() async throws {
        while asking != nil, seconds < (askedAt ?? 0) + Seconds.picture { try await wait(Seconds.step) }
        asking?.cancel()
        asking = nil
    }

    /// Takes what there is of the piece that hangs now, and keeps the last one while there is nothing better.
    private func look() {
        guard let ref = source.hung(), ref != shown else { return }
        if picture != nil, shown == nil, !isSoft {
            // The page before has shown it.
            shown = ref
            return
        }
        guard let here = source.here(ref) else { return }
        if here.isSharp {
            picture = here.image
            isSoft = false
            shown = ref
        } else if picture == nil {
            soften { here.image }
        }
    }

    private func soften(_ image: @escaping @MainActor () async -> CGImage?) {
        guard !isSoftening else { return }
        isSoftening = true
        Task { [weak self] in
            var smooth: CGImage?
            if let small = await image() { smooth = await Glow.smooth(small) }
            guard let self else { return }
            self.isSoftening = false
            guard let smooth, self.picture == nil else { return }
            self.picture = smooth
            self.isSoft = true
        }
    }

    /// Now and then, and at once when there is something else to say.
    private func say() {
        guard truth != stage, !truth.isLike(stage) || seconds - saidAt >= Seconds.words else { return }
        stage = truth
        saidAt = seconds
    }

    // MARK: Waiting

    private func came() {
        quiet = 0
        isLost = false
        progress.show()
    }

    /// Until the frame answers.
    private func answer(until end: Double = .infinity) async throws {
        while source.link() != .fresh, seconds < end { try await wait(Seconds.step) }
        try Task.checkCancellation()
    }

    /// By the time that `run` counts.
    private func wait(_ time: Double) async throws {
        let end = seconds + time - 0.001
        while seconds < end { try await pause(.seconds(Seconds.step)) }
        try Task.checkCancellation()
    }
}

// MARK: What it says

extension GettingReady {
    /// The page, in the words and with the buttons of the way to a frame.
    var page: FindPage {
        ReadyWords.page(link: link, isLost: isLost, isStuck: isStuck, canOpen: canOpen, mayLeave: mayLeave, isBuilding: isBuilding,
                        stage: stage)
    }

    /// Its line for VoiceOver, which does not read a running number again and again.
    var spoken: String {
        let text = page.text
        guard case .coming(_, let total) = stage, text == ReadyWords.line(stage) else { return text }
        return "\(total.formatted()) pictures are on their way"
    }
}

/// The step as words. Plain functions of what they are given.
enum ReadyWords {
    static let title = "Getting your pictures"
    static let openNow = "Open now", openAnyway = "Open anyway", enterPIN = "Enter the PIN"

    static func page(link: LinkState, isLost: Bool, isStuck: Bool, canOpen: Bool, mayLeave: Bool = false,
                     isBuilding: Bool = false, stage: GettingReady.Stage = .finding) -> FindPage {
        let open = FindPage.Key(title: canOpen ? openNow : openAnyway, act: .open)
        var page = FindPage(title: title, text: line(stage), second: canOpen || isStuck || mayLeave ? open : nil)
        page.hasBar = true
        if isStuck { page.main = FindPage.Key(title: Words.tryAgain, act: .again) }
        switch link {
        case .pinNeeded:
            page.text = "Your frame asks for its PIN."
            page.main = FindPage.Key(title: enterPIN, act: .pin)
            page.second = open
        case .networkRefused:
            page.text = "Allow Local Network in Settings."
            page.main = FindPage.Key(title: "Open Settings", act: .settings)
            page.second = open
        case .unknownName:
            page.text = "Your frame does not accept this address yet."
            page.main = FindPage.Key(title: Words.tryAgain, act: .again)
            page.second = open
        case .starting:
            page.text = "Your frame is just starting."
        case .silent:
            page.text = lost
        case .asking, .fresh:
            if isLost {
                page.text = lost
            } else if isBuilding {
                page.text = "Your frame is getting them ready."
            } else if isStuck {
                page.text = "Nothing has come for a while."
            }
        }
        return page
    }

    /// One line, which gets more exact with everything that is known.
    static func line(_ stage: GettingReady.Stage) -> String {
        switch stage {
        case .finding: return "Finding your library"
        case .library(let count): return count == 1 ? "1 piece is on your frame" : "\(count.formatted()) pieces are on your frame"
        case .coming(let have, let total): return "\(have.formatted()) of \(total.formatted())"
        case .sharp(let have, let total):
            return (have < total ? "\(have.formatted()) are here. " : "All \(total.formatted()) are here. ") + "Almost there."
        }
    }

    private static let lost = "The link broke off. It goes on by itself."

    /// For VoiceOver, at every quarter and no more often.
    static func quarter(_ share: Double) -> String? {
        let quarter = Int(share * 4)
        return (1...3).contains(quarter) ? "\(quarter * 25) percent" : nil
    }
}
