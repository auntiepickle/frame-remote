import XCTest
@testable import FrameRemote

/// A frame with a library, as far as an upload sees it, and with the faults of an older one: it keeps what arrived of a photo that
/// was cut, and puts "-2" behind a name that is taken.
private final class PretendFrame: @unchecked Sendable {
    enum Fate {
        case whole, cut, wholeButNoAnswer, sentTwice, busy, refused(Int, String), silence
        /// The time for the upload runs out, and from then on nobody is there.
        case hourOver
        /// A page of something else.
        case strange
    }

    struct Shown: Equatable {
        var key: String
        var seconds: String?
    }

    private let lock = NSLock()
    private var fates: [Fate]
    private var stored: [String: Int] = [:]
    private var showings: [Shown] = []
    private var known: [String: String] = [:]
    private var silent = false
    private var isBusyOnce = false
    private var name = "Hall"
    let can: [String]
    let pin: String?
    let bytes: Int

    init(_ fates: [Fate] = [], can: [String] = [], pin: String? = nil, bytes: Int) {
        self.fates = fates
        self.can = can
        self.pin = pin
        self.bytes = bytes
    }

    /// The sizes of what it has, by name.
    var library: [String: Int] { lock.withLock { stored } }
    var shown: [Shown] { lock.withLock { showings } }
    func setSilent(_ on: Bool) { lock.withLock { silent = on } }
    func setBusyOnce() { lock.withLock { isBusyOnce = true } }
    func setName(_ new: String) { lock.withLock { name = new } }

    func answer(_ seen: StubProtocol.Seen) -> StubProtocol.Reply {
        lock.withLock { reply(to: seen) }
    }

    private func reply(to seen: StubProtocol.Seen) -> StubProtocol.Reply {
        if silent { return .failure(.timedOut) }
        guard let url = URLComponents(string: seen.url) else { return .plain(400, "no address") }
        var query: [String: String] = [:]
        for item in url.queryItems ?? [] { query[item.name] = item.value }
        if url.path != "/state", let pin, seen.headers["X-EO2-PIN"] != pin {
            return .json(401, #"{"ok":false,"msg":"PIN required"}"#)
        }
        switch url.path {
        case "/state" where isBusyOnce:
            isBusyOnce = false
            return .json(503, #"{"ok":false,"busy":true,"msg":"busy"}"#)
        case "/state":
            let words = can.map { "\"\($0)\"" }.joined(separator: ",")
            return .json(200, #"{"app":{"version":"9.9","name":"\#(name)","can":[\#(words)],"pinSet":\#(pin != nil)},"media":{}}"#)
        case "/library.json":
            let list = stored.map { #"{"key":"local:Photos/\#($0.key)","size":\#($0.value)}"# }.joined(separator: ",")
            return .json(200, #"{"albums":[{"name":"Photos","files":[\#(list)]}]}"#)
        case "/library/delete":
            let name = (query["key"] ?? "").replacingOccurrences(of: "local:Photos/", with: "")
            return stored.removeValue(forKey: name) == nil ? .json(404, #"{"ok":false,"msg":"not found"}"#)
                : .json(200, #"{"ok":true}"#)
        case "/show":
            showings.append(Shown(key: query["key"] ?? "", seconds: query["seconds"]))
            return .json(200, #"{"ok":true,"move":{"id":1}}"#)
        case "/upload":
            let once = can.contains("uploadonce") ? query["once"] : nil
            if let once, let name = known[once] { return saved(name) }
            return upload(query["name"] ?? "", once)
        default:
            return .json(200, "{}")
        }
    }

    private func saved(_ name: String) -> StubProtocol.Reply {
        .json(200, #"{"ok":true,"saved":["local:Photos/\#(name)"],"failed":[]}"#)
    }

    private func upload(_ name: String, _ once: String?) -> StubProtocol.Reply {
        switch fates.isEmpty ? .whole : fates.removeFirst() {
        case .whole:
            return saved(store(name, bytes))
        case .cut:
            _ = store(name, bytes / 2)
            return .failure(.networkConnectionLost)
        case .wholeButNoAnswer:
            let name = store(name, bytes)
            if let once { known[once] = name }
            return .failure(.timedOut)
        case .sentTwice:
            _ = store(name, bytes / 2)
            return saved(store(name, bytes))
        case .busy:
            return .json(503, #"{"ok":false,"busy":true,"msg":"busy"}"#, ["Retry-After": "1"])
        case .refused(let status, let message):
            return .json(status, #"{"ok":false,"msg":"\#(message)"}"#)
        case .silence:
            return .silence
        case .hourOver:
            silent = true
            return .failure(.timedOut)
        case .strange:
            return .answer(200, "text/html", [:], Data("<p>Welcome</p>".utf8))
        }
    }

    private func store(_ name: String, _ size: Int) -> String {
        let dot = name.lastIndex(of: ".") ?? name.endIndex
        var free = name, number = 2
        while stored[free] != nil {
            free = "\(name[..<dot])-\(number)\(name[dot...])"
            number += 1
        }
        stored[free] = size
        return free
    }
}

/// Something that happens once, and that others wait for or look at.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isPassed = false

    var isOpen: Bool { lock.withLock { isPassed } }
    func open() { lock.withLock { isPassed = true } }
}

@MainActor
final class OutboxTests: XCTestCase {
    private let place = URL.temporaryDirectory.appending(path: "OutboxTests-" + UUID().uuidString, directoryHint: .isDirectory)
    private let suite = "OutboxTests"
    private let bytes = 1000
    private var delegates: [String: any URLSessionDelegate] = [:]
    /// Whether something waited, each time that the outbox told it.
    private var looks: [Bool] = []

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: place)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        delegates = [:]
        looks = []
    }

    private var files: OutboxFiles { OutboxFiles(folder: place.appending(path: "outbox", directoryHint: .isDirectory)) }

    private func makePhoto(_ name: String = "chosen.jpg") throws -> URL {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let photo = place.appending(path: name, directoryHint: .notDirectory)
        try Data(count: bytes).write(to: photo)
        return photo
    }

    private func makeBook() throws -> (FrameBook, FrameRecord) {
        let book = FrameBook(try XCTUnwrap(UserDefaults(suiteName: suite)))
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "eo2.local"))
        book.frames = [record]
        return (book, record)
    }

    /// `clientPause` is what the client does before it asks a busy frame again.
    private func makeOutbox(_ frame: PretendFrame, _ book: FrameBook, pin: String? = nil,
                            clientPause: @escaping FrameClient.Pause = { _ in }) -> Outbox {
        StubProtocol.answerAll { frame.answer($0) }
        let asking = URLSession(configuration: StubProtocol.configuration)
        return Outbox(files: files, book: book,
                      makeAPI: { FrameClient(address: $0, pin: $1, session: asking, pause: clientPause) },
                      pin: { _ in pin },
                      makeSession: { [weak self] id, delegate in
                          self?.delegates[id] = delegate
                          return URLSession(configuration: StubProtocol.configuration, delegate: delegate, delegateQueue: nil)
                      },
                      pause: { _ in },
                      planLook: { [weak self] in self?.looks.append($0) })
    }

    /// Two photos that `add` could not send: it plans a look at once, and another one when it knows.
    private func addTwoThatStay(_ outbox: Outbox, _ record: FrameRecord) async throws {
        outbox.add([try makePhoto(), try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("the frame was asked for") { looks.count >= 2 }
        XCTAssertEqual(looks, [true, true])
        XCTAssertEqual(outbox.items.map { $0.step }, [.waiting, .waiting])
        XCTAssertEqual(uploads.count, 0)
    }

    /// Waits until it is so, 5 s at most.
    private func waitUntil(_ what: String, _ isSo: () -> Bool) async throws {
        for _ in 0..<500 {
            if isSo() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Never: " + what)
    }

    private func isSaved(_ item: Outgoing?) -> Bool {
        if case .saved = item?.step { return true } else { return false }
    }

    private func isFailed(_ item: Outgoing?) -> Bool {
        if case .failed = item?.step { return true } else { return false }
    }

    private var uploads: [StubProtocol.Seen] { StubProtocol.seen.filter { $0.url.contains("/upload?") } }

    func testAPhotoArrivesAndIsPutUp() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame(bytes: bytes)
        let outbox = makeOutbox(frame, book)
        let photo = try makePhoto()
        outbox.add([photo, photo], album: "Photos", first: .oneTurn, frame: record.id)
        XCTAssertEqual(outbox.items.map { $0.putUp }, [.oneTurn, .notNow])
        XCTAssertNotNil(outbox.progress)
        try await waitUntil("both saved") { outbox.items.allSatisfy { isSaved($0) } }
        try await waitUntil("hung") { outbox.items[0].hasHung }

        let first = outbox.items[0]
        XCTAssertEqual(first.step, .saved("local:Photos/" + first.name))
        XCTAssertEqual(frame.shown, [PretendFrame.Shown(key: "local:Photos/" + first.name)])
        XCTAssertNil(outbox.progress)
        XCTAssertNil(files.file(of: first.id))
        XCTAssertEqual(files.items(), outbox.items)
        outbox.stop(first.id)
        XCTAssertEqual(outbox.items.count, 1)
        XCTAssertEqual(frame.library.count, 2)
    }

    /// An older frame lists it as if all were well. Only its size tells.
    func testAPhotoThatWasCutIsDeletedAndSentAgain() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.cut, .whole], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(frame.library, [outbox.items[0].name: bytes])
        XCTAssertEqual(uploads.count, 2)
    }

    func testAPhotoWhoseAnswerWasLostIsNotSentAgain() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.wholeButNoAnswer], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(frame.library, [outbox.items[0].name: bytes])
        XCTAssertEqual(uploads.count, 1)
    }

    /// iOS sends again by itself, and the app hears only of the last time.
    func testWhatIOSSentTwiceIsThereOnce() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.sentTwice], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(Array(frame.library.values), [bytes])
        XCTAssertEqual(outbox.items[0].step, frame.library.keys.first.map { Outgoing.Step.saved("local:Photos/" + $0) })
    }

    func testAFrameThatKnowsTheRepeatIsNotSearched() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.wholeButNoAnswer], can: ["uploadonce"], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(frame.library, [outbox.items[0].name: bytes])
        XCTAssertEqual(uploads.count, 2)
        XCTAssertEqual(Set(uploads.map { $0.url }).count, 1, "The same once both times")
        XCTAssertFalse(StubProtocol.seen.contains { $0.url.contains("/library.json") })
    }

    func testAFailedOneIsTriedAgain() async throws {
        let (book, record) = try makeBook()
        let outbox = makeOutbox(PretendFrame([.refused(403, "Not now"), .whole], bytes: bytes), book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("failed") { isFailed(outbox.items.first) }
        outbox.again(outbox.items[0].id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
    }

    func testAfterFifteenMinutesItIsKeptAndNotPutUp() async throws {
        let (book, record) = try makeBook()
        let item = Outgoing(frame: record.id, name: "photo-1.jpg", album: "Photos", bytes: bytes, putUp: .oneTurn,
                            addedAt: Date(timeIntervalSinceNow: -1000))
        try files.add(item, file: try makePhoto())
        let frame = PretendFrame(bytes: bytes)
        let outbox = makeOutbox(frame, book)
        await outbox.refresh()
        try await waitUntil("saved") { isSaved(outbox.items.first) && outbox.items.first?.putUp == .notNow }
        XCTAssertEqual(frame.shown, [])
    }

    func testUntilATimeNeedsAFrameThatCan() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame(can: ["showfor"], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .until(Date(timeIntervalSinceNow: 600)), frame: record.id)
        try await waitUntil("shown") { !frame.shown.isEmpty }
        let seconds = try XCTUnwrap(frame.shown[0].seconds.flatMap { Int($0) })
        XCTAssertTrue((590...600).contains(seconds), "\(seconds)")
    }

    /// The frame would say no before it reads the photo, and the phone would try for a day.
    func testWhatWouldBeRefusedDoesNotSetOut() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame(pin: "1234", bytes: bytes)
        let outbox = makeOutbox(frame, book, pin: "9999")
        outbox.add([try makePhoto(), try makePhoto("chosen.heic")], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("failed") { outbox.items.allSatisfy { isFailed($0) } }
        XCTAssertEqual(uploads.count, 0)
        XCTAssertNil(outbox.progress)
    }

    func testARefusalSaysTheFramesWords() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.busy, .refused(415, "No room"), .refused(415, "No room")], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("failed") { isFailed(outbox.items.first) }
        XCTAssertEqual(outbox.items[0].step, .failed("No room"))
        XCTAssertEqual(uploads.count, 3)
        XCTAssertNotNil(files.file(of: outbox.items[0].id))
    }

    /// Today's frame can lose the file of a second try to the end of the first one.
    func testAFirst415IsNotBelieved() async throws {
        let (book, record) = try makeBook()
        let outbox = makeOutbox(PretendFrame([.refused(415, "No such file"), .whole], bytes: bytes), book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(uploads.count, 2)
    }

    /// The frame says so when the body ended early or stood still for a minute.
    func testACutPhotoIsSentAgain() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.refused(400, "Cut"), .refused(400, "Cut"), .whole], can: ["uploadonce"], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(uploads.count, 3)
        // One photo, one id.
        XCTAssertEqual(Set(uploads.map { $0.url }).count, 1)
    }

    /// iOS says that the photo is through just while `refresh` asks the frame what became of it.
    func testAnAnswerThatComesWhileTheFrameIsAskedIsNotLost() async throws {
        let (book, record) = try makeBook()
        var item = Outgoing(frame: record.id, name: "photo-4.jpg", album: "Photos", bytes: bytes, putUp: .notNow, addedAt: Date())
        item.step = .sending
        try files.add(item, file: try makePhoto())
        // A frame that is not searched, so that only the answer can tell.
        let frame = PretendFrame(can: ["uploadonce"], bytes: bytes)
        frame.setBusyOnce()
        let gate = Gate(), through = Gate()
        let outbox = makeOutbox(frame, book, clientPause: { _ in
            while !gate.isOpen { try await Task.sleep(for: .milliseconds(10)) }
        })
        let refreshing = Task { await outbox.refresh() }
        try await waitUntil("the frame is asked") { StubProtocol.seen.contains { $0.url.hasSuffix("/state") } }

        let id = UploadRequest.appSession
        let delegate = try XCTUnwrap(delegates[id])
        let other = URLSession(configuration: StubProtocol.configuration, delegate: delegate, delegateQueue: nil)
        defer { other.finishTasksAndInvalidate() }
        let task = other.uploadTask(with: UploadRequest.make(to: record.home, pin: nil, for: item),
                                    fromFile: try XCTUnwrap(files.file(of: item.id)))
        task.taskDescription = item.id.uuidString
        task.resume()
        try await waitUntil("the photo is through") { task.state == .completed }
        try await Task.sleep(for: .milliseconds(100))
        let waking = Task {
            await outbox.finishEvents(for: id)
            through.open()
        }
        delegate.urlSessionDidFinishEvents?(forBackgroundURLSession: other)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(through.isOpen, "The app may be stopped now, and the photo is not settled")

        gate.open()
        await waking.value
        XCTAssertTrue(isSaved(outbox.items.first))
        await refreshing.value
        XCTAssertEqual(uploads.count, 1)
    }

    /// The app was stopped after the photo had arrived and before it was put up.
    func testAShowingThatIsStillOpenIsMadeUpFor() async throws {
        let (book, record) = try makeBook()
        var item = Outgoing(frame: record.id, name: "photo-5.jpg", album: "Photos", bytes: bytes, putUp: .oneTurn, addedAt: Date())
        item.step = .saved("local:Photos/photo-5.jpg")
        try files.add(item, file: try makePhoto())
        let frame = PretendFrame(bytes: bytes)
        let outbox = makeOutbox(frame, book)
        await outbox.refresh()
        await outbox.refresh()
        XCTAssertEqual(frame.shown, [PretendFrame.Shown(key: "local:Photos/photo-5.jpg")])
        XCTAssertEqual(files.items().map { $0.hasHung }, [true])
    }

    func testAShowingThatCannotBeMadeUpForIsOffered() async throws {
        let (book, record) = try makeBook()
        var item = Outgoing(frame: record.id, name: "photo-6.jpg", album: "Photos", bytes: bytes, putUp: .oneTurn,
                            addedAt: Date(timeIntervalSinceNow: -1000))
        item.step = .saved("local:Photos/photo-6.jpg")
        try files.add(item, file: try makePhoto())
        let frame = PretendFrame(bytes: bytes)
        let outbox = makeOutbox(frame, book)
        await outbox.refresh()
        XCTAssertEqual(frame.shown, [])
        XCTAssertEqual(files.items().map { $0.putUp }, [.notNow])
        XCTAssertEqual(outbox.items, files.items())
    }

    func testInAnotherNetworkThePhotoIsTakenBack() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.silence, .whole], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("under way") { uploads.count == 1 }

        // Something else is there now.
        frame.setName("Kitchen")
        outbox.networkChanged()
        XCTAssertEqual(outbox.items.map { $0.step }, [.waiting])
        await outbox.refresh()
        XCTAssertEqual(outbox.items.map { $0.step }, [.waiting])
        XCTAssertEqual(uploads.count, 1)
        XCTAssertEqual(looks.last, true)

        frame.setName("Hall")
        await outbox.refresh()
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(uploads.count, 2)
    }

    func testAnotherAddressMakesTheTaskAnew() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.silence, .whole], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("under way") { uploads.count == 1 }

        var moved = record
        moved.lastAddress = FrameAddress(host: "10.0.0.9")
        book.frames = [moved]
        outbox.addressChanged(of: record.id)
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(uploads.map { URL(string: $0.url)?.host() }, ["eo2.local", "10.0.0.9"])
    }

    func testASilentFrameGetsNoTaskUntilItIsBack() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame(bytes: bytes)
        frame.setSilent(true)
        let outbox = makeOutbox(frame, book)
        try await addTwoThatStay(outbox, record)
        await outbox.refresh()
        XCTAssertEqual(outbox.items.map { $0.step }, [.waiting, .waiting])
        XCTAssertEqual(looks.last, true)

        frame.setSilent(false)
        await outbox.look()
        XCTAssertFalse(outbox.items.contains { $0.step == .waiting }, "All tasks are made at once")
        XCTAssertEqual(looks.last, false)
        try await waitUntil("both saved") { outbox.items.allSatisfy { isSaved($0) } }
    }

    /// Neither a private photo nor the PIN goes to whatever has the frame's address on another network.
    func testAnotherFrameAtTheAddressGetsNothing() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame(pin: "1234", bytes: bytes)
        frame.setName("Kitchen")
        let outbox = makeOutbox(frame, book, pin: "1234")
        try await addTwoThatStay(outbox, record)
        XCTAssertFalse(StubProtocol.seen.contains { $0.headers["X-EO2-PIN"] != nil })

        frame.setName("Hall")
        await outbox.refresh()
        try await waitUntil("both saved") { outbox.items.allSatisfy { isSaved($0) } }
    }

    func testAfterAnHourItWaitsAgain() async throws {
        let (book, record) = try makeBook()
        let frame = PretendFrame([.hourOver, .whole], bytes: bytes)
        let outbox = makeOutbox(frame, book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("the hour is over") { uploads.count == 1 && outbox.items.first?.step == .waiting }
        await outbox.refresh()
        XCTAssertEqual(uploads.count, 1)
        XCTAssertEqual(looks.last, true)

        frame.setSilent(false)
        await outbox.refresh()
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(uploads.count, 2)
    }

    func testAStrangersPageIsNoRefusal() async throws {
        let (book, record) = try makeBook()
        let outbox = makeOutbox(PretendFrame([.strange, .whole], bytes: bytes), book)
        outbox.add([try makePhoto()], album: "Photos", first: .notNow, frame: record.id)
        try await waitUntil("waiting again") { uploads.count == 1 && outbox.items.first?.step == .waiting }
        await outbox.refresh()
        try await waitUntil("saved") { isSaved(outbox.items.first) }
    }

    func testAfterADayItFails() async throws {
        let (book, record) = try makeBook()
        let item = Outgoing(frame: record.id, name: "photo-3.jpg", album: "Photos", bytes: bytes, putUp: .oneTurn,
                            addedAt: Date(timeIntervalSinceNow: -90000))
        try files.add(item, file: try makePhoto())
        let frame = PretendFrame(bytes: bytes)
        frame.setSilent(true)
        let outbox = makeOutbox(frame, book)
        await outbox.refresh()
        XCTAssertEqual(outbox.items.map { $0.step }, [.failed("Can't reach the frame.")])
        XCTAssertEqual(looks.last, false)
    }

    /// iOS stops the app when this returns, and never lets it go if it does not.
    func testTheEventsOfASessionAreWaitedFor() async throws {
        let (book, _) = try makeBook()
        let outbox = makeOutbox(PretendFrame(bytes: bytes), book)
        let id = UploadRequest.appSession
        let waiting = Task { await outbox.finishEvents(for: id) }
        try await waitUntil("the session is open") { delegates[id] != nil }
        delegates[id]?.urlSessionDidFinishEvents?(forBackgroundURLSession: .shared)
        await waiting.value

        let given = Task { await outbox.finishEvents(for: id) }
        given.cancel()
        await given.value
    }

    func testAPhotoFromTheShareSheetIsSent() async throws {
        let (book, record) = try makeBook()
        let outbox = makeOutbox(PretendFrame(bytes: bytes), book)
        XCTAssertEqual(outbox.items, [])
        let item = Outgoing(frame: record.id, name: "photo-2.jpg", album: "Photos", bytes: bytes, putUp: .notNow, addedAt: Date())
        try files.add(item, file: try makePhoto())
        await outbox.refresh()
        try await waitUntil("saved") { isSaved(outbox.items.first) }
        XCTAssertEqual(outbox.items.map { $0.id }, [item.id])
    }
}
