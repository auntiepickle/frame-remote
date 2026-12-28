import XCTest
@testable import FrameRemote

/// Answers in place of the network. A row of answers is given in its order, and the last one again and again.
final class StubProtocol: URLProtocol {
    enum Reply {
        case answer(Int, String, [String: String], Data)
        case failure(URLError.Code)
        /// Begins, and breaks off after these bytes.
        case cut([String: String], Data)
        case silence

        static func json(_ status: Int, _ text: String, _ headers: [String: String] = [:]) -> Reply {
            .answer(status, "application/json", headers, Data(text.utf8))
        }

        static func plain(_ status: Int, _ text: String) -> Reply {
            .answer(status, "text/plain; charset=utf-8", [:], Data(text.utf8))
        }
    }

    struct Seen {
        var method: String
        var url: String
        var headers: [String: String]
        var body: Data
    }

    private final class Row {
        var replies: [Reply]
        init(_ replies: [Reply]) { self.replies = replies }
        func next() -> Reply { replies.count > 1 ? replies.removeFirst() : replies.first ?? .silence }
    }

    private static let lock = NSLock()
    private static var answer: (Seen) -> Reply = { _ in .silence }
    private static var requests: [Seen] = []

    static var seen: [Seen] { lock.withLock { requests } }

    static func session(_ replies: [Reply]) -> URLSession {
        let row = Row(replies)
        answerAll { _ in row.next() }
        return URLSession(configuration: configuration)
    }

    /// For tests with several sessions. `answer` is called by one request at a time.
    static func answerAll(_ answer: @escaping (Seen) -> Reply) {
        lock.withLock {
            self.answer = answer
            requests = []
        }
    }

    static var configuration: URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [StubProtocol.self]
        settings.urlCache = nil
        return settings
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let seen = Seen(method: request.httpMethod ?? "", url: request.url?.absoluteString ?? "",
                        headers: request.allHTTPHeaderFields ?? [:], body: StubProtocol.body(of: request))
        let reply: Reply = StubProtocol.lock.withLock {
            StubProtocol.requests.append(seen)
            return StubProtocol.answer(seen)
        }
        switch reply {
        case .silence:
            break
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .cut(let headers, let data):
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            // iOS drops what it has not handed on yet.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                self.client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            }
        case .answer(let status, let type, let headers, let data):
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                                 headerFields: headers.merging(["Content-Type": type]) { old, _ in old })
            else { return }
            if (300..<400).contains(status), let place = headers["Location"].flatMap({ URL(string: $0) }) {
                // As the real one does. Whoever follows it asks there.
                var next = request
                next.url = place
                client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// URLSession hands a body on as a stream.
    private static func body(of request: URLRequest) -> Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer[0..<count])
        }
    }
}

/// How long the client wanted to wait each time.
private final class Pauses: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Duration] = []

    var list: [Duration] { lock.withLock { all } }
    func add(_ pause: Duration) { lock.withLock { all.append(pause) } }
}

final class FrameClientTests: XCTestCase {
    private var pauses = Pauses()
    private let good = #"{"app":{"version":"9.9"},"media":{"screenOn":true}}"#

    override func setUp() {
        pauses = Pauses()
    }

    private func makeClient(_ replies: StubProtocol.Reply..., pin: String? = nil) -> FrameClient {
        let pauses = self.pauses
        return FrameClient(address: FrameAddress(host: "eo2.local"), pin: pin, session: StubProtocol.session(replies),
                           pause: { pauses.add($0) })
    }

    private func failure<T>(_ work: () async throws -> T) async -> FrameError? {
        do {
            _ = try await work()
            return nil
        } catch {
            return error as? FrameError
        }
    }

    // MARK: The pack

    /// What `take` was given.
    private actor Taken {
        private(set) var heads: [String] = []
        private(set) var bytes = Data()
        func take(_ part: PackPart) {
            switch part {
            case .head(let id, let from, let size): heads.append("\(id) \(from) \(size)")
            case .bytes(let data): bytes.append(data)
            }
        }
    }

    private func headers(_ from: Int, _ size: Int) -> [String: String] {
        ["Content-Type": "application/octet-stream", "X-EO2-Pack": "p1", "X-EO2-Pack-From": "\(from)", "X-EO2-Pack-Size": "\(size)"]
    }

    func testThePackComesInParts() async throws {
        let all = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0) }), taken = Taken()
        let client = makeClient(.answer(200, "application/octet-stream", headers(0, 5000), all), pin: "1234")
        try await client.pack(id: nil, from: 0, have: nil) { part in
            await taken.take(part)
            return true
        }
        let heads = await taken.heads, bytes = await taken.bytes
        XCTAssertEqual(heads, ["p1 0 5000"])
        XCTAssertEqual(bytes, all)
        XCTAssertEqual(StubProtocol.seen.first?.headers["X-EO2-PIN"], "1234", "As for the library")
        XCTAssertNil(StubProtocol.seen.first?.headers["If-None-Match"])
    }

    func testABrokenPackLeavesWhatHasCome() async {
        let taken = Taken(), some = Data(repeating: 1, count: 3000)
        let client = makeClient(.cut(headers(700, 9000), some))
        let error = await failure {
            try await client.pack(id: "p1", from: 700, have: nil) { part in
                await taken.take(part)
                return true
            }
        }
        XCTAssertEqual(error, .noAnswer)
        XCTAssertEqual(StubProtocol.seen.count, 1, "Whoever asked goes on, not the client")
        XCTAssertTrue(StubProtocol.seen[0].url.hasSuffix("/pictures.pack?v=p1&from=700"))
        let heads = await taken.heads, bytes = await taken.bytes
        XCTAssertEqual(heads, ["p1 700 9000"])
        XCTAssertEqual(bytes, some)
    }

    func testThePackIsStillTheSame() async throws {
        let taken = Taken()
        try await makeClient(.answer(304, "", [:], Data())).pack(id: nil, from: 0, have: "p1") { part in
            await taken.take(part)
            return true
        }
        let heads = await taken.heads
        XCTAssertEqual(heads, [])
        XCTAssertEqual(StubProtocol.seen.first?.headers["If-None-Match"], "\"p1\"")
        let client = makeClient(.answer(304, "", [:], Data()))
        let error = await failure { try await client.pack(id: nil, from: 0, have: nil) { _ in true } }
        XCTAssertEqual(error, .notAFrame, "Nobody has asked for that")
    }

    func testNoPack() async {
        let expected: [(StubProtocol.Reply, FrameError)] = [
            (.json(401, #"{"ok":false,"msg":"PIN required"}"#), .pinNeeded),
            (.json(403, #"{"ok":false,"msg":"PIN required"}"#), .pinNeeded),
            (.plain(404, "not found"), .refused(status: 404, message: "not found")),
            (.answer(200, "text/html", [:], Data("<p>Welcome</p>".utf8)), .notAFrame),
            (.failure(.timedOut), .noAnswer)
        ]
        for (reply, error) in expected {
            let client = makeClient(reply)
            let found = await failure { try await client.pack(id: nil, from: 0, have: nil) { _ in true } }
            XCTAssertEqual(found, error)
        }
    }

    func testAPackInTheMaking() async {
        let expected: [([String: String], Double)] = [(["Retry-After": "5"], 5), (["Retry-After": "900"], 30), ([:], 3)]
        for (header, after) in expected {
            let client = makeClient(.json(503, #"{"ok":false,"busy":true,"msg":"soon"}"#, header))
            do {
                try await client.pack(id: nil, from: 0, have: nil) { _ in true }
                XCTFail("There is none")
            } catch {
                XCTAssertEqual(error as? PackInTheMaking, PackInTheMaking(after: after))
            }
        }
    }

    // MARK: Errors

    func testEachAnswerHasItsError() async {
        let expected: [(StubProtocol.Reply, FrameError)] = [
            (.json(401, #"{"ok":false,"msg":"PIN required","login":"/login"}"#), .pinNeeded),
            (.json(421, #"{"ok":false,"msg":"unknown host"}"#), .unknownName),
            (.json(400, #"{"ok":false,"msg":"key required"}"#), .refused(status: 400, message: "key required")),
            (.json(200, #"{"ok":false,"msg":"not now"}"#), .refused(status: 200, message: "not now")),
            (.json(200, #"{"ok":false,"action":"next","fired":false}"#), .refused(status: 200, message: "")),
            (.plain(404, "not found"), .refused(status: 404, message: "not found")),
            (.json(200, "{"), .unreadable),
            (.answer(200, "text/html", [:], Data("<p>Welcome</p>".utf8)), .notAFrame),
            (.answer(404, "text/html", [:], Data("<p>No</p>".utf8)), .notAFrame),
            (.answer(302, "text/html", [:], Data()), .notAFrame),
            (.json(500, #"{"error":"of something else"}"#), .notAFrame)
        ]
        for (reply, error) in expected {
            let client = makeClient(reply)
            let found = await failure { try await client.show("a/b.png", seconds: nil) }
            XCTAssertEqual(found, error)
            XCTAssertEqual(StubProtocol.seen.count, 1, "\(error)")
        }
    }

    /// The PIN stands in the request, and would go along.
    func testARedirectIsNotFollowed() async {
        let client = makeClient(.answer(302, "text/html", ["Location": "http://192.0.2.1/show"], Data()),
                                .json(200, #"{"ok":true}"#), pin: "1234")
        _ = await failure { try await client.show("a/b.png", seconds: nil) }
        XCTAssertFalse(StubProtocol.seen.isEmpty)
        XCTAssertFalse(StubProtocol.seen.contains { $0.url.contains("192.0.2.1") })
    }

    func testAnotherServersJSONIsNoFrame() async {
        let client = makeClient(.json(200, #"{"app":{"name":"Something"}}"#))
        let found = await failure { try await client.state() }
        XCTAssertEqual(found, .notAFrame)
    }

    // MARK: Asking again

    func testTheStateIsAskedForOnce() async {
        let client = makeClient(.failure(.timedOut))
        let found = await failure { try await client.state() }
        XCTAssertEqual(found, .noAnswer)
        XCTAssertEqual(StubProtocol.seen.count, 1)
    }

    func testAChangeGoesAgainWithTheSameOnce() async throws {
        let client = makeClient(.failure(.timedOut), .json(200, #"{"ok":true,"move":{"id":3}}"#))
        let answer = try await client.control(.next, once: "tap-1")
        XCTAssertEqual(answer.move?.id, 3)
        XCTAssertEqual(StubProtocol.seen.map { $0.url },
                       Array(repeating: "http://eo2.local:8080/control?action=next&once=tap-1", count: 2))
        XCTAssertEqual(StubProtocol.seen.map { $0.method }, ["POST", "POST"])
        XCTAssertEqual(pauses.list, [.seconds(1)])
    }

    func testAChangeGivesUpAfterTheSecondSilence() async {
        let client = makeClient(.failure(.cannotConnectToHost))
        let found = await failure { try await client.control(.previous, once: "tap-2") }
        XCTAssertEqual(found, .noAnswer)
        XCTAssertEqual(StubProtocol.seen.count, 2)
    }

    /// The frame may have switched its screen, started again and forgotten the `once`: a second toggle would switch it back.
    func testTheScreensToggleIsNeverRepeated() async {
        for silence in [URLError.Code.timedOut, .networkConnectionLost, .cannotConnectToHost] {
            let client = makeClient(.failure(silence), .json(200, #"{"ok":true}"#))
            let found = await failure { try await client.control(.toggleScreen, once: "tap-3") }
            XCTAssertEqual(found, .noAnswer)
            XCTAssertEqual(StubProtocol.seen.count, 1)
        }
    }

    func testAScreenThatIsToldWhatToBeIsAskedAgain() async throws {
        let client = makeClient(.failure(.timedOut), .json(200, #"{"ok":true}"#))
        _ = try await client.control(.screen(on: true), once: "tap-4")
        XCTAssertEqual(StubProtocol.seen.count, 2)
    }

    func testATimeLimitIsNoClockBesideTheRequest() {
        XCTAssertEqual(FrameClient.session.configuration.timeoutIntervalForResource,
                       URLSessionConfiguration.ephemeral.timeoutIntervalForResource)
        XCTAssertFalse(FrameClient.session.configuration.waitsForConnectivity)
    }

    func testAListIsAskedForThreeTimes() async {
        let client = makeClient(.failure(.timedOut))
        let found = await failure { try await client.library(etag: nil) }
        XCTAssertEqual(found, .noAnswer)
        XCTAssertEqual(StubProtocol.seen.count, 3)
        XCTAssertEqual(pauses.list, [.seconds(2), .seconds(6)])
    }

    func testALostConnectionIsNotCounted() async throws {
        let client = makeClient(.failure(.networkConnectionLost), .json(200, good))
        let state = try await client.state()
        XCTAssertEqual(state.app?.version, "9.9")
        XCTAssertEqual(pauses.list, [])
    }

    func testAConnectionLostTwiceIsNoAnswer() async {
        let client = makeClient(.failure(.networkConnectionLost))
        let found = await failure { try await client.state() }
        XCTAssertEqual(found, .noAnswer)
        XCTAssertEqual(StubProtocol.seen.count, 2)
    }

    func testABusyFrameIsAskedAgainAfterItsTime() async throws {
        let busy = StubProtocol.Reply.json(503, #"{"ok":false,"busy":true,"msg":"busy"}"#, ["Retry-After": "2"])
        let client = makeClient(busy, busy, .json(200, #"{"ok":true}"#))
        _ = try await client.setHeart(true, "a/b.png")
        XCTAssertEqual(pauses.list, [.seconds(2.0), .seconds(2.0)])
    }

    func testBusyToTheEnd() async {
        let client = makeClient(.json(503, #"{"ok":false,"busy":true,"msg":"busy"}"#, ["Retry-After": "0"]))
        let found = await failure { try await client.filters() }
        XCTAssertEqual(found, .busy)
        XCTAssertEqual(StubProtocol.seen.count, 6)
    }

    func testStartingIsNotBusy() async {
        let client = makeClient(.json(503, #"{"ok":false,"starting":true,"busy":true,"msg":"the frame is starting"}"#))
        let found = await failure { try await client.filters() }
        XCTAssertEqual(found, .starting(phase: nil))
    }

    func testAPieceThatIsGoneAfterASilenceWasDeleted() async throws {
        let gone = StubProtocol.Reply.json(404, #"{"ok":false,"msg":"no such item"}"#)
        try await makeClient(.failure(.timedOut), gone).delete("a/b.png")

        let client = makeClient(gone)
        let found = await failure { try await client.delete("a/b.png") }
        XCTAssertEqual(found, .refused(status: 404, message: "no such item"))
    }

    func testCancelling() async throws {
        let client = makeClient(.silence)
        let task = Task { try await client.state() }
        for _ in 0..<500 where StubProtocol.seen.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(StubProtocol.seen.count, 1)
        task.cancel()
        switch await task.result {
        case .success: XCTFail("There was no answer to give")
        case .failure(let error): XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(StubProtocol.seen.count, 1)
    }

    // MARK: What is sent

    func testHeaders() async throws {
        _ = try await makeClient(.json(200, "{}"), pin: "1234").settings()
        XCTAssertEqual(StubProtocol.seen.first?.headers["X-EO2-PIN"], "1234")
        XCTAssertEqual(StubProtocol.seen.first?.headers["X-Requested-With"], "eo2")

        _ = try await makeClient(.json(200, "{}")).settings()
        XCTAssertNil(StubProtocol.seen.first?.headers["X-EO2-PIN"])
    }

    func testThePINGoesOnlyWhereItIsNeeded() async throws {
        // What comes back does not matter here.
        let client = makeClient(.json(200, "{}"), pin: "1234")
        _ = try? await client.state()
        _ = try? await client.collection(etag: nil)
        _ = try? await client.picture("/cover", [("album", "a")])
        _ = try? await client.picture("/thumb", [("key", "a")])
        _ = try? await client.picture("/thumb", [("key", "a"), ("s", "480")])
        XCTAssertEqual(StubProtocol.seen.count, 5)
        XCTAssertEqual(StubProtocol.seen.filter { $0.headers["X-EO2-PIN"] != nil }.map { $0.url }, [])

        _ = try? await client.picture("/thumb", [("key", "a"), ("s", "960")])
        _ = try? await client.library(etag: nil)
        _ = try? await client.clip(of: "a", onWall: false)
        _ = try? await client.picture("/preview.png", [])
        _ = try? await client.picture("/file", [("key", "a")])
        _ = try? await client.show("a", seconds: nil)
        XCTAssertEqual(StubProtocol.seen.count, 11)
        XCTAssertEqual(StubProtocol.seen.dropFirst(5).filter { $0.headers["X-EO2-PIN"] != "1234" }.map { $0.url }, [])
    }

    /// Nor does it go there when the frame says that it wants one.
    func testNoSecondTryWithThePIN() async {
        let client = makeClient(.json(401, #"{"ok":false,"msg":"PIN required"}"#), pin: "1234")
        let found = await failure { try await client.collection(etag: nil) }
        XCTAssertEqual(found, .pinNeeded)
        XCTAssertEqual(StubProtocol.seen.count, 1)
        XCTAssertNil(StubProtocol.seen.first?.headers["X-EO2-PIN"])
    }

    func testATagGoesOutAndNothingNewComesBack() async throws {
        let list = #"{"wings":[{"id":"a","name":"A","galleries":[]}]}"#
        let first = try await makeClient(.json(200, list, ["ETag": "\"j-1\""])).collection(etag: nil)
        guard case .new(let found, etag: let etag) = first else { return XCTFail("That was new") }
        XCTAssertEqual(found.groups.count, 1)
        XCTAssertEqual(etag, "\"j-1\"")

        let second = try await makeClient(.answer(304, "application/json", [:], Data())).collection(etag: etag)
        guard case .same = second else { return XCTFail("That was the same") }
        XCTAssertEqual(StubProtocol.seen.first?.headers["If-None-Match"], "\"j-1\"")
    }

    /// Just after a start the frame has no list yet, and says when to ask again.
    func testTheListOfClips() async throws {
        let list = #"{"clips": {"a#b@0123456789abcdef": ["7e4a01c3", 3, 3000, 1]}}"#
        let client = makeClient(.json(503, #"{"ok": false, "busy": true}"#, ["Retry-After": "2"]), .json(200, list, ["ETag": "\"c-1\""]))
        guard case .new(let found, etag: let etag) = try await client.clips(etag: nil) else { return XCTFail("That was new") }
        XCTAssertEqual(found.clips["a#b@0123456789abcdef"], ClipEntry(version: "7e4a01c3", bytes: 3, milliseconds: 3000, isCells: true))
        XCTAssertEqual(etag, "\"c-1\"")
        XCTAssertEqual(StubProtocol.seen.map { $0.url }, Array(repeating: "http://eo2.local:8080/clips.json", count: 2))

        guard case .same = try await makeClient(.answer(304, "application/json", [:], Data())).clips(etag: etag) else {
            return XCTFail("That was the same")
        }
        XCTAssertEqual(StubProtocol.seen.first?.headers["If-None-Match"], "\"c-1\"")
    }

    func testAControlSaysWhatItWants() async throws {
        let expected: [(ControlAction, String)] = [
            (.next, "action=next"), (.previous, "action=previous"), (.toggleScreen, "action=screen"),
            (.screen(on: false), "action=screen&on=0"), (.brightness(40), "action=brightness&level=40")
        ]
        for (action, query) in expected {
            _ = try await makeClient(.json(200, #"{"ok":true}"#)).control(action, once: "x")
            XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/control?\(query)&once=x")
        }
    }

    func testShowingWithAndWithoutALength() async throws {
        let yes = StubProtocol.Reply.json(200, #"{"ok":true}"#)
        _ = try await makeClient(yes).show("a/b.png", seconds: nil)
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/show?key=a%2Fb.png")
        _ = try await makeClient(yes).show("a/b.png", seconds: 600)
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/show?key=a%2Fb.png&seconds=600")
    }

    func testAGallerysNameStaysWhole() async throws {
        let yes = StubProtocol.Reply.json(200, #"{"ok":true}"#)
        try await makeClient(yes).hang(["Thin, and thick"])
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/playlist?albums=Thin%2C%20and%20thick%7C")
        try await makeClient(yes).hang([])
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/playlist?albums=")
    }

    func testAHoldNamesOneThing() async throws {
        let yes = StubProtocol.Reply.json(200, #"{"ok":true}"#)
        _ = try await makeClient(yes).setHold(Hold(seconds: 90), "a")
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/hold?key=a&seconds=90")
        _ = try await makeClient(yes).setHold(Hold(), "a")
        XCTAssertEqual(StubProtocol.seen.first?.url, "http://eo2.local:8080/hold?key=a")
    }

    func testSettingsGoOutAsJSON() async throws {
        let settings = try await makeClient(.json(200, #"{"name":"Hall","web":{"extraHosts":["10.0.0.9"]}}"#))
            .save(settings: ["web": .object(["extraHosts": .array([.string("10.0.0.9")])])])
        XCTAssertEqual(settings.extraHosts, ["10.0.0.9"])
        let seen = try XCTUnwrap(StubProtocol.seen.first)
        XCTAssertEqual(seen.method, "POST")
        XCTAssertEqual(seen.headers["Content-Type"], "application/json")
        XCTAssertEqual(String(decoding: seen.body, as: UTF8.self), #"{"web":{"extraHosts":["10.0.0.9"]}}"#)
    }

    func testANote() async throws {
        let yes = StubProtocol.Reply.json(200, #"{"ok":true,"move":{"id":9}}"#)
        _ = try await makeClient(yes).putUp(note: "Tea?", style: "paper", effect: "", seconds: 60)
        let seen = try XCTUnwrap(StubProtocol.seen.first)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: seen.body),
                       .object(["text": .string("Tea?"), "style": .string("paper"), "dwell": .number(60)]))
        _ = try await makeClient(yes).takeNoteDown()
        XCTAssertEqual(StubProtocol.seen.first?.method, "DELETE")
    }

    // MARK: Pictures and games

    func testPictures() async throws {
        let bytes = Data([1, 2, 3])
        let done = try await makeClient(.answer(200, "image/webp", ["X-EO2-Key": "local:B%C3%A4ume/100%25.png"], bytes)).picture("/preview.png", [])
        XCTAssertEqual(done.data, bytes)
        XCTAssertEqual(done.key, "local:B\u{E4}ume/100%.png")
        XCTAssertNil(done.pendingFor)

        let headers = ["X-EO2-Thumb": "pending", "Retry-After": "7"]
        let pending = try await makeClient(.answer(200, "image/webp", headers, bytes)).picture("/thumb", [("key", "a")])
        XCTAssertEqual(pending.pendingFor, 7)

        let client = makeClient(.plain(404, "no thumbnail"))
        let found = await failure { try await client.picture("/thumb", [("key", "b")]) }
        XCTAssertEqual(found, .refused(status: 404, message: "no thumbnail"))
    }

    func testTheArcade() async throws {
        let arcade = try await makeClient(.json(200, #"""
        {"ok":true,"cartridges":[{"title":"Example","id":"c1"},{"id":"no title"}],"playing":"c1","asked":null}
        """#)).arcade()
        XCTAssertEqual(arcade.cartridges.map { $0.title }, ["Example"])
        XCTAssertEqual(arcade.now.playing, "c1")
        XCTAssertNil(arcade.now.asked)

        let client = makeClient(.json(200, #"{"ok":false,"msg":"no arcade here"}"#))
        let found = await failure { try await client.arcade() }
        XCTAssertEqual(found, .refused(status: 200, message: "no arcade here"))
    }
}
