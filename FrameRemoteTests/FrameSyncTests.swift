import XCTest
@testable import FrameRemote

/// A frame and a phone of which a test says how each step goes. Time runs as fast as the test.
@MainActor
private final class SyncStage {
    var link = LinkState.fresh
    /// What each try does before it comes through; nil: nothing.
    var stateTries: [any Error] = [], listTries: [any Error] = [], packTries: [any Error] = []
    var missing: Set<PicturePack.Name>? = []
    /// False: the frame says that there is nothing new.
    var hasNewPack = true
    /// Those that the frame does not have either.
    var stays: Set<PicturePack.Name> = []
    var holds = false
    /// The answers for one picture; without one it does not come. And what is on the frame besides those that are missing.
    var singles: [PicturePack.Name: SyncPiece.Answer] = [:]
    var singleTries: [any Error] = []
    var gone: Set<PicturePack.Name> = []
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var log: [String] = [], said: [String] = [], told: [FrameError] = []
    private(set) var isHeld: [Bool] = []
    var looksLater = false
    var onPause: @MainActor (Double) -> Void = { _ in }
    private(set) var pauses: [Double] = []

    /// With each picture that is asked for by itself.
    var onOne: @MainActor () -> Void = {}

    private func one(_ name: String, _ tries: inout [any Error]) throws {
        log.append(name)
        if name.hasPrefix("one") { onOne() }
        if !tries.isEmpty { throw tries.removeFirst() }
    }

    func makeSync() -> FrameSync {
        let source = SyncSource(link: { self.link }, readState: { try self.one("state", &self.stateTries) },
                                readLists: { try self.one("lists", &self.listTries) }, missing: { self.missing },
                                readPictures: { begun in
                                    self.log.append("pack")
                                    if self.hasNewPack, self.packTries.isEmpty { begun() }
                                    while self.holds { try await Task.sleep(for: .milliseconds(1)) }
                                    if !self.packTries.isEmpty { throw self.packTries.removeFirst() }
                                    if self.hasNewPack { self.missing = self.stays }
                                },
                                present: { $0.subtracting(self.gone) },
                                newest: { $0.sorted(by: >).map { SyncPiece(name: $0, ref: .tile("\($0)", t: 1)) } },
                                one: { piece in
                                    try self.one("one \(piece.name)", &self.singleTries)
                                    let answer = self.singles[piece.name] ?? .unknown
                                    if answer == .came { self.missing?.remove(piece.name) }
                                    return answer
                                },
                                askAgain: { self.log.append("sight") }, tidy: { self.log.append("tidy") },
                                tryAgain: { self.log.append("again") }, holdOthers: { self.isHeld.append($0) },
                                tell: { self.told.append($0) }, announce: { self.said.append($0) })
        return FrameSync(source, now: { self.date }, pause: { time in
            let seconds = Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18
            // The result stands there until the test is over.
            if seconds == FrameSync.Seconds.result || (seconds == FrameSync.Seconds.look && !self.looksLater) {
                return try await Task.sleep(for: .seconds(60))
            }
            await Task.yield()
            try Task.checkCancellation()
            self.pauses.append(seconds)
            self.onPause(seconds)
        })
    }
}

@MainActor
final class FrameSyncTests: XCTestCase {
    private let stage = SyncStage()

    private func until(_ isTrue: () -> Bool, _ line: UInt = #line) async {
        for _ in 0..<2000 where !isTrue() { try? await Task.sleep(for: .milliseconds(1)) }
        XCTAssertTrue(isTrue(), line: line)
    }

    private func run(_ sync: FrameSync) async {
        sync.start()
        await until { !sync.isRunning }
    }

    func testTheOrder() async {
        stage.missing = [1, 2, 3]
        stage.stays = [3]
        let sync = stage.makeSync()
        XCTAssertEqual(sync.moment, .rest)
        XCTAssertNil(sync.at)
        await run(sync)
        XCTAssertEqual(stage.log, ["state", "lists", "pack", "one 3", "sight", "tidy"])
        XCTAssertEqual(sync.moment, .done(2, making: 0, more: 0), "Of the third one the frame says that it has none")
        XCTAssertNotNil(sync.at)
        XCTAssertEqual(stage.isHeld, [true, false])
        XCTAssertEqual(stage.said, ["Syncing", "2 new pictures"])
        sync.stop()
    }

    func testNothingNew() async {
        stage.hasNewPack = false
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(stage.log, ["state", "lists", "pack", "sight", "tidy"])
        XCTAssertEqual(sync.moment, .done(0, making: 0, more: 0))
        XCTAssertEqual(stage.said.last, "Up to date")
        XCTAssertNotNil(sync.at)
        sync.stop()
    }

    /// The frame makes its pack anew only some minutes after a change, and says until then that there is nothing new.
    func testNewOnesThatThePackDoesNotHaveYet() async {
        stage.hasNewPack = false
        stage.missing = [1, 2, 7]
        stage.singles = [7: .came, 2: .beingMade, 1: .came]
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(stage.log, ["state", "lists", "pack", "one 7", "one 2", "one 1", "sight", "tidy"], "The newest first")
        XCTAssertEqual(sync.moment, .done(2, making: 1, more: 0))
        XCTAssertEqual(stage.said.last, "2 new pictures, 1 still being made")
        XCTAssertNil(sync.at, "It is not up to date")
        sync.stop()
    }

    /// Without asking the frame: the rest comes by itself, and then the line is true again.
    func testTheRestComesLater() async {
        stage.hasNewPack = false
        stage.missing = [2, 3]
        stage.singles = [2: .beingMade, 3: .beingMade]
        stage.looksLater = true
        let looks = Box(0)
        stage.onPause = { [stage] seconds in
            guard seconds == FrameSync.Seconds.look else { return }
            looks.value += 1
            stage.date += seconds
            stage.missing = looks.value < 3 ? [3] : []
        }
        let sync = stage.makeSync(), begun = stage.date
        sync.start()
        await until { sync.moment == .rest && sync.at != nil }
        XCTAssertEqual(sync.at, begun, "The frame was asked then, and not since")
        XCTAssertEqual(looks.value, 3)
        XCTAssertEqual(stage.log.filter { $0 == "state" }.count, 1)
        sync.stop()
    }

    /// A broken picture, or a program that never draws: nobody is told of it for ever.
    func testOneThatNeverGetsAPicture() async {
        stage.hasNewPack = false
        stage.missing = [4]
        stage.singles = [4: .beingMade]
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(0, making: 1, more: 0))
        stage.date += FrameSync.Seconds.making + 1
        await run(sync)
        XCTAssertEqual(sync.moment, .done(0, making: 0, more: 0))
        XCTAssertNotNil(sync.at)
        sync.stop()
    }

    func testNotTooManyByThemselves() async {
        stage.hasNewPack = false
        stage.missing = Set((1...50).map { PicturePack.Name($0) })
        stage.singles = Dictionary(uniqueKeysWithValues: (1...50).map { (PicturePack.Name($0), SyncPiece.Answer.came) })
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(stage.log.filter { $0.hasPrefix("one") }.count, FrameSync.Seconds.most)
        XCTAssertEqual(sync.moment, .done(20, making: 0, more: 30))
        sync.stop()
    }

    func testNotForTooLong() async {
        stage.hasNewPack = false
        stage.missing = [1, 2, 3]
        stage.singles = [1: .came, 2: .came, 3: .came]
        stage.onOne = { [stage] in stage.date += FrameSync.Seconds.singles - 5 }
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(2, making: 0, more: 1))
        sync.stop()
    }

    /// Somebody deletes one while it runs. That is no new picture.
    func testOneThatIsGoneMeanwhile() async {
        stage.missing = [1, 2]
        stage.gone = [2]
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(1, making: 0, more: 0))
        sync.stop()
    }

    /// It was asked, and more nobody knows.
    func testAFrameWithoutThePack() async {
        stage.missing = nil
        stage.hasNewPack = false
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(nil, making: 0, more: 0))
        XCTAssertEqual(stage.said.last, "Synced")
        XCTAssertNotNil(sync.at)
        sync.stop()
    }

    func testItSaysHowManyComeAndASecondTapDoesNothing() async {
        stage.missing = [1, 2]
        stage.holds = true
        let sync = stage.makeSync()
        sync.start()
        await until { sync.moment == .getting(2) }
        XCTAssertTrue(sync.hasLists)
        sync.start()
        sync.start()
        await sync.pulled()
        XCTAssertTrue(sync.isRunning, "Whoever pulled at a list does not wait for the pictures")
        stage.holds = false
        await until { !sync.isRunning }
        XCTAssertEqual(stage.log, ["state", "lists", "pack", "sight", "tidy"])
        XCTAssertEqual(stage.isHeld, [true, false])
        sync.stop()
    }

    /// The link breaks in the middle of the pack. It goes on when the frame answers again, and what came before counts.
    func testABrokenLinkGoesOn() async {
        stage.missing = [1, 2, 3]
        stage.packTries = [FrameError.noAnswer]
        let sync = stage.makeSync(), wasBroken = Box(false)
        stage.onPause = { [stage] seconds in
            guard sync.moment == .broken else { return }
            if !wasBroken.value {
                wasBroken.value = true
                stage.link = .silent(since: Date())
                stage.missing = [3]
                // It looks for the frame at once.
                sync.start()
            } else if stage.pauses.count > 5 {
                stage.link = .fresh
            }
        }
        await run(sync)
        XCTAssertTrue(wasBroken.value)
        XCTAssertEqual(stage.log, ["state", "lists", "pack", "again", "state", "lists", "pack", "sight", "tidy"])
        XCTAssertEqual(sync.moment, .done(3, making: 0, more: 0))
        XCTAssertEqual(stage.said, ["Syncing", SyncWords.broken, "3 new pictures"])
        sync.stop()
    }

    func testTheFrameSaysWhenToAskAgain() async {
        stage.missing = [1]
        stage.packTries = [PackInTheMaking(after: 7)]
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(1, making: 0, more: 0))
        XCTAssertEqual(stage.pauses, [7])
        sync.stop()
    }

    func testAPackThatTakesTooLong() async {
        stage.missing = [1, 2]
        stage.singles = [1: .beingMade, 2: .came]
        stage.packTries = Array(repeating: PackInTheMaking(after: 15), count: 9)
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .done(1, making: 1, more: 0), "What it has already comes by itself")
        XCTAssertEqual(stage.pauses, [15, 15])
        XCTAssertNil(sync.at, "It is not up to date")
        sync.stop()
    }

    func testWhatOnlyTheOwnerCanMend() async {
        stage.listTries = [FrameError.pinNeeded]
        let sync = stage.makeSync()
        await run(sync)
        XCTAssertEqual(sync.moment, .failed(.pinNeeded))
        XCTAssertEqual(stage.told, [.pinNeeded])
        XCTAssertEqual(stage.log, ["state", "lists"])
        XCTAssertEqual(stage.isHeld, [true, false])
        sync.stop()
    }

    /// After a broken link it does not wait for something that will not come back by itself.
    func testTheLinkComesBackAnotherWay() async {
        let all: [(link: LinkState, problem: FrameError)] = [(.pinNeeded, .pinNeeded), (.networkRefused, .networkRefused),
                                                             (.unknownName, .unknownName)]
        for (link, problem) in all {
            let stage = SyncStage()
            stage.stateTries = [FrameError.noAnswer]
            stage.onPause = { [stage] _ in stage.link = link }
            let sync = stage.makeSync()
            await run(sync)
            XCTAssertEqual(sync.moment, .failed(problem))
            XCTAssertEqual(stage.told, problem == .pinNeeded ? [.pinNeeded] : [])
            XCTAssertEqual(stage.log, ["state"])
            XCTAssertNotEqual(stage.said.last, SyncWords.line(.failed(nil), at: nil, now: stage.date), "It says why")
            sync.stop()
        }
    }

    /// Nobody holds a pulled list for ever.
    func testAPulledListWithoutTheFrame() async {
        stage.stateTries = Array(repeating: FrameError.noAnswer, count: 1000)
        let sync = stage.makeSync()
        await sync.pulled()
        XCTAssertEqual(stage.told, [.noAnswer])
        sync.stop()
        XCTAssertFalse(sync.isRunning)
        XCTAssertEqual(stage.isHeld, [true, false])
    }

    func testTheWords() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ago(_ seconds: Double) -> String { SyncWords.line(.rest, at: now.addingTimeInterval(-seconds), now: now) }
        XCTAssertEqual([-5, 0, 59, 60, 300, 3599, 3600, 7300, 86_400, 200_000].map(ago),
                       ["Synced just now", "Synced just now", "Synced just now", "Synced 1 minute ago", "Synced 5 minutes ago",
                        "Synced 59 minutes ago", "Synced 1 hour ago", "Synced 2 hours ago", "Synced 1 day ago", "Synced 2 days ago"])
        XCTAssertEqual(SyncWords.line(.getting(24), at: nil, now: now), "Getting 24 new pictures")
        XCTAssertEqual(SyncWords.line(.getting(1), at: nil, now: now), "Getting 1 new picture")
        func done(_ count: Int?, _ making: Int = 0, _ more: Int = 0) -> String {
            SyncWords.line(.done(count, making: making, more: more), at: nil, now: now)
        }
        XCTAssertEqual([done(0), done(1), done(2), done(nil), done(1, 1), done(0, 1), done(0, 3)],
                       ["Up to date", "1 new picture", "2 new pictures", "Synced", "1 new picture, 1 still being made",
                        "1 picture still being made", "3 pictures still being made"])
        XCTAssertEqual([done(20, 0, 30), done(20, 2, 30), done(0, 2, 30), done(0, 0, 1)],
                       ["20 new pictures, 30 more to come", "20 new pictures, 2 still being made, 30 more to come",
                        "2 pictures still being made, 30 more to come", "1 picture still to come"])
        XCTAssertFalse(SyncWords.line(.rest, at: nil, now: now).isEmpty)
    }

    // MARK: What is taken away

    func testWhatChangedOrIsGone() async throws {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let pictures = PictureStore(folder: place), frame = FrameAPIOnlyPack()
        frame.answer = Picture(data: PicturesOnly.png(9, 16))
        pictures.api = { frame }
        let refs: [(ref: PictureRef, stays: Bool)] = [(.tile("a", t: 1), false), (.tile("a", t: 2), true), (.tile("gone", t: 1), false),
                                                      (.small("a", t: 2), true)]
        for one in refs { _ = try await pictures.fetch(one.ref) }
        let asked = pictures.soft.asked
        pictures.soft.askAgain()
        XCTAssertEqual(pictures.soft.asked, asked + 1)

        await pictures.keepOnly([], [:], can: [])
        var isThere = await pictures.isKept(.tile("gone", t: 1))
        XCTAssertTrue(isThere, "An empty library takes nothing away")
        let gallery = Gallery(name: "One", covers: [Gallery.Cover(key: "a", t: 2)])
        await pictures.keepOnly([gallery], ["a": Piece(key: "a", mtime: 2)], can: [])
        for one in refs {
            isThere = await pictures.isKept(one.ref)
            XCTAssertEqual(isThere, one.stays, "\(one.ref)")
        }
        let kept = await pictures.areKept(refs.map { $0.ref })
        XCTAssertEqual(kept, [.tile("a", t: 2), .small("a", t: 2)])
    }

    func testWhatThePackLacks() async throws {
        let pieces = [Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 2), Piece(key: "c", mtime: 3), Piece(key: "page")]
        let library = await PackLibrary.of(pieces), picture = Data([1])
        let bytes = MadePack.bytes([(key: "a", t: 1, data: picture), (key: "b", t: 1, data: picture), (key: "page", t: 9, data: picture)])
        let pack = try XCTUnwrap(PicturePack(bytes))
        let lacking = library.lacking(in: pack)
        XCTAssertEqual(lacking, [PicturePack.name(of: "b"), PicturePack.name(of: "c")])
        let found = await PackLibrary.pieces(lacking, of: pieces)
        XCTAssertEqual(found.map { $0.piece.key }, ["c", "b"], "The newest first")
    }
}
