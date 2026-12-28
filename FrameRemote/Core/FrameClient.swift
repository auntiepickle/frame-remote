import Foundation
import Network

/// Time limits, retries, Retry-After, the headers and the error for each answer, at one address.
///
/// A time limit means that no new byte came for so long (`timeoutInterval`). There is no clock beside a request: a long list
/// that still arrives over a slow link must not be thrown away and begun again.
///
/// Every request but one can be sent twice without harm, and so an answer that got lost is asked for again. For the changes that
/// was read in the server's code: `control` carries `once`, by which the frame knows the second one; everything else says what
/// shall be, not what shall change. At each function stands what a second one does. The one is `toggleScreen`.
actor FrameClient: FrameAPI {
    typealias Pause = @Sendable (Duration) async throws -> Void

    private let address: FrameAddress
    private let pin: String?
    private let session: URLSession
    private let pause: Pause

    /// The PIN goes along with every request that needs it (`Call.isForAnybody`): give one only for an address that has shown
    /// itself to be this frame.
    /// `pause` is there for the tests, which do not wait.
    init(address: FrameAddress, pin: String?, session: URLSession = FrameClient.session,
         pause: @escaping Pause = { try await Task.sleep(for: $0) }) {
        self.address = address
        self.pin = pin
        self.session = session
        self.pause = pause
    }

    /// No cookies, no cache of its own, few connections: each new one costs a round trip, and the frame serves 48 in all.
    static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.httpMaximumConnectionsPerHost = 6
        settings.waitsForConnectivity = false
        settings.timeoutIntervalForRequest = 25
        return URLSession(configuration: settings)
    }()

    // MARK: Reads

    func state() async throws -> FrameState {
        let state = try await document(FrameState.self, ask(Call("/state", kind: .state)))
        // Something else in the house may answer with JSON, too.
        guard state.app?.version != nil, state.media != nil else { throw FrameError.notAFrame }
        return state
    }

    func collection(etag: String?) async throws -> Wanted<CollectionList> {
        let reply = try await ask(Call("/collection.json", kind: .heavy, etag: etag))
        if reply.status == 304 { return .same }
        return .new(try await document(CollectionList.self, reply), etag: reply.etag)
    }

    func library(etag: String?) async throws -> Wanted<Library> {
        let reply = try await ask(Call("/library.json", kind: .heavy, etag: etag))
        if reply.status == 304 { return .same }
        return .new(try await document(Library.self, reply), etag: reply.etag)
    }

    func filters() async throws -> Filters {
        try await document(Filters.self, ask(Call("/filters.json")))
    }

    func noteStyles() async throws -> NoteStyles {
        try await document(NoteStyles.self, ask(Call("/notes")))
    }

    func settings() async throws -> FrameSettings {
        FrameSettings(try await fields(ask(Call("/settings.json"))))
    }

    func schedule() async throws -> Schedule {
        try await document(Schedule.self, ask(Call("/schedule")))
    }

    func arcade() async throws -> Arcade {
        // Says no with status 200 when it cannot list them.
        let reply = try await ask(Call("/arcade/cartridges", kind: .heavy))
        _ = try await agreed(reply)
        let list = try await document(CartridgeList.self, reply)
        let now = try await document(ArcadeNow.self, reply)
        return Arcade(cartridges: list.cartridges ?? [], now: now)
    }

    func arcadeNow() async throws -> ArcadeNow {
        try await document(ArcadeNow.self, ask(Call("/arcade/play")))
    }

    func clip(of key: PieceKey, onWall: Bool) async throws -> ClipAnswer {
        var query = [("key", key)]
        if onWall { query.append(("wall", "1")) }
        return try await document(ClipAnswer.self, ask(Call("/clip.json", query, kind: .heavy)))
    }

    func clips(etag: String?) async throws -> Wanted<ClipList> {
        let reply = try await ask(Call("/clips.json", kind: .heavy, etag: etag))
        if reply.status == 304 { return .same }
        return .new(try await document(ClipList.self, reply), etag: reply.etag)
    }

    /// One picture. How many at a time, and in which order, is for the caller to say: the frame draws two.
    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture {
        let reply = try await ask(Call(path, query, kind: .heavy))
        guard reply.type.hasPrefix("image/"), !reply.data.isEmpty else { throw FrameError.notAFrame }
        // Between 3 s and 2 minutes, as the frame's own pages wait.
        let wait: Double? = reply.isPending ? min(120, max(3, reply.retryAfter ?? 10)) : nil
        return Picture(data: reply.data, pendingFor: wait, key: reply.key, etag: reply.etag)
    }

    /// The caller goes on by itself when it breaks off, so nothing is repeated here. Byte by byte from iOS, in parts to the caller: so
    /// what has come before a break is kept.
    nonisolated func pack(id: String?, from: Int, have: String?, _ take: @Sendable (PackPart) async throws -> Bool) async throws {
        var query: [(String, String)] = []
        if let id, from > 0 { query = [("v", id), ("from", String(from))] }
        let request = await self.request(for: Call("/pictures.pack", query, kind: .heavy, etag: have.map { "\"\($0)\"" }))
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        } catch {
            throw await problem(of: error)
        }
        // Also when somebody has enough.
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw FrameError.notAFrame }
        let reply = Reply(http, Data())
        if reply.status == 304, have != nil { return }
        var rest = bytes.makeAsyncIterator()
        guard reply.status == 200, reply.type.hasPrefix("application/octet-stream"),
              let name = http.value(forHTTPHeaderField: "X-EO2-Pack"),
              let size = http.value(forHTTPHeaderField: "X-EO2-Pack-Size").flatMap({ Int($0) }), size > 0 else {
            var words = Data()
            while words.count < 4096, let byte = try? await rest.next() { words.append(byte) }
            let problem = FrameClient.problem(status: reply.status, type: reply.type, data: words)
            switch problem {
            case .busy: throw PackInTheMaking(after: min(30, max(1, reply.retryAfter ?? 3)))
            case .refused(403, _): throw FrameError.pinNeeded
            default: throw problem
            }
        }
        let start = http.value(forHTTPHeaderField: "X-EO2-Pack-From").flatMap { Int($0) } ?? 0
        guard try await take(.head(id: name, from: start, size: size)) else { return }

        var part = Data()
        while true {
            let next: UInt8?
            do {
                next = try await rest.next()
            } catch {
                if !part.isEmpty { _ = try? await take(.bytes(part)) }
                throw await problem(of: error)
            }
            guard let byte = next else { break }
            part.append(byte)
            // A sixth of a second on a slow link: so the progress moves evenly.
            if part.count >= 2048 {
                guard try await take(.bytes(part)) else { return }
                part = Data()
            }
        }
        if !part.isEmpty { _ = try await take(.bytes(part)) }
    }

    /// What it means that there was no answer, or no more of it.
    private nonisolated func problem(of error: any Error) async -> any Error {
        if error is CancellationError { return error }
        guard let error = error as? URLError else { return FrameError.noAnswer }
        switch error.code {
        case .cancelled: return CancellationError()
        case .badServerResponse, .cannotParseResponse: return FrameError.notAFrame
        case .notConnectedToInternet, .cannotFindHost:
            return await isLocalNetworkRefused() ? FrameError.networkRefused : FrameError.noAnswer
        default: return FrameError.noAnswer
        }
    }

    // MARK: Changes
    // Always POST or DELETE, also where the frame takes a GET: iOS repeats a GET by itself when it finds a kept connection dead.

    /// A second one with the same `once` changes nothing and gets the first answer, as long as the frame has not started again:
    /// that loses the answer and the `once`. Next would then go one too far; a toggle would undo itself, and is not repeated.
    func control(_ action: ControlAction, once: String) async throws -> Answer {
        var query: [(String, String)]
        switch action {
        case .next: query = [("action", "next")]
        case .previous: query = [("action", "previous")]
        case .toggleScreen: query = [("action", "screen")]
        case .screen(let on): query = [("action", "screen"), ("on", on ? "1" : "0")]
        case .brightness(let level): query = [("action", "brightness"), ("level", String(level))]
        }
        query.append(("once", once))
        return try await agreed(ask(Call("/control", query, method: "POST", isRepeated: action != .toggleScreen)))
    }

    /// A second one shows the same piece from its beginning; Previous does not see it twice.
    func show(_ key: PieceKey, seconds: Int?) async throws -> Answer {
        var query = [("key", key)]
        if let seconds { query.append(("seconds", String(seconds))) }
        return try await change("/show", query)
    }

    /// A second one finds its game on the wall, which plays on, or still in preparation, which begins anew.
    func play(cartridge id: String) async throws -> ArcadeNow {
        let reply = try await ask(Call("/arcade/play", [("id", id)], method: "POST"))
        _ = try await agreed(reply)
        return try await document(ArcadeNow.self, reply)
    }

    /// These three set a mark, and a second one finds it set: the wall moves on at most once.
    func setHeart(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await change("/favourite", [("key", key), ("on", on ? "1" : "0")])
    }

    func setLess(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await change("/less", [("key", key), ("on", on ? "1" : "0")])
    }

    func setTakenDown(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await change("/hide", [("key", key), ("on", on ? "1" : "0")])
    }

    /// A second one finds the same time set and does nothing. Without any of the three it is the gallery's time again.
    func setHold(_ hold: Hold, _ key: PieceKey) async throws -> Answer {
        var query = [("key", key)]
        if let loops = hold.loops {
            query.append(("loops", String(loops)))
        } else if let seconds = hold.seconds {
            query.append(("seconds", String(seconds)))
        } else if let games = hold.games {
            query.append(("games", String(games)))
        }
        return try await change("/hold", query)
    }

    /// A second one finds nothing to delete and gets a 404, which then means that the first one came through.
    func delete(_ key: PieceKey) async throws {
        let reply = try await ask(Call("/library/delete", [("key", key)], method: "POST", isDoneWhenGone: true))
        if reply.status != 404 { _ = try await agreed(reply) }
    }

    /// A second one hangs the same again; the piece on the wall begins its time anew.
    func hang(_ galleries: [String]) async throws {
        // The frame splits at "|", and at commas only where there is none. A last "|" keeps a name with a comma whole.
        let names = galleries.isEmpty ? "" : galleries.joined(separator: "|") + "|"
        _ = try await change("/playlist", [("albums", names)])
    }

    /// A second one sets the same filter and draws the piece on the wall once more.
    func setFilter(_ id: String, for target: FilterTarget) async throws {
        var query = [("id", id)]
        switch target {
        case .wall:
            query.append(("scope", "wall"))
        case .piece(let key):
            query.append(("scope", "piece"))
            query.append(("target", key))
        }
        _ = try await change("/filter", query)
    }

    /// A second one sets the same.
    func setAutomaticBrightness(_ on: Bool) async throws {
        _ = try await change("/ambient", [("auto", on ? "true" : "false")])
    }

    /// A second one writes the same values.
    func save(settings: [String: JSONValue]) async throws -> FrameSettings {
        let body = try JSONEncoder().encode(settings)
        let reply = try await ask(Call("/settings.json", method: "POST", body: body))
        _ = try await agreed(reply)
        return FrameSettings(try await fields(reply))
    }

    /// A second one puts the same note in place of the first; its time begins anew.
    func putUp(note: String, style: String, effect: String, seconds: Int) async throws -> Answer {
        var fields: [String: JSONValue] = ["text": .string(note), "dwell": .number(Double(seconds))]
        // Left out, the frame takes its own.
        if !style.isEmpty { fields["style"] = .string(style) }
        if !effect.isEmpty { fields["effect"] = .string(effect) }
        let body = try JSONEncoder().encode(fields)
        return try await agreed(ask(Call("/pixel", method: "POST", body: body)))
    }

    /// A second one finds no note and says yes as well, but without a `move`.
    func takeNoteDown() async throws -> Answer {
        try await agreed(ask(Call("/pixel", method: "DELETE")))
    }

    /// A second one ends what has ended.
    func dismissMusic() async throws {
        _ = try await change("/nowplaying/dismiss", [])
    }

    // MARK: One request, until it is answered

    private struct Call: Sendable {
        enum Kind: Sendable {
            case state, small, heavy

            /// How long nothing may arrive.
            var limit: TimeInterval {
                switch self {
                case .state: return 6
                case .small: return 12
                case .heavy: return 25          // the frame lets it wait for its turn for 12 s
                }
            }

            /// Before each further try when there was no answer. Whoever wants the state asks again anyway.
            var pauses: [Duration] {
                switch self {
                case .state: return []
                case .small: return [.seconds(1)]
                case .heavy: return [.seconds(2), .seconds(6)]
                }
            }
        }

        let path: String
        let query: [(String, String)]
        let kind: Kind
        let method: String
        let etag: String?
        let body: Data?
        let isDoneWhenGone: Bool
        let isRepeated: Bool

        init(_ path: String, _ query: [(String, String)] = [], kind: Kind = .small, method: String = "GET",
             etag: String? = nil, body: Data? = nil, isDoneWhenGone: Bool = false, isRepeated: Bool = true) {
            self.path = path
            self.query = query
            self.kind = kind
            self.method = method
            self.etag = etag
            self.body = body
            self.isDoneWhenGone = isDoneWhenGone
            self.isRepeated = isRepeated
        }

        /// The frame answers these also without the PIN, which then has no reason to travel. Not /clip.json: without the PIN it
        /// says that there is no clip.
        var isForAnybody: Bool {
            switch path {
            case "/state", "/cover", "/collection.json": return true
            case "/thumb": return !query.contains { $0.0 == "s" && $0.1 == "960" }
            default: return false
            }
        }
    }

    private struct Reply: Sendable {
        let status: Int
        let data: Data
        let type: String
        let etag: String?
        let retryAfter: Double?
        let isPending: Bool
        let key: String?

        init(_ response: HTTPURLResponse, _ data: Data) {
            status = response.statusCode
            self.data = data
            type = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            etag = response.value(forHTTPHeaderField: "ETag")
            retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap { Double($0) }
            isPending = response.value(forHTTPHeaderField: "X-EO2-Thumb") == "pending"
            // Percent-encoded by the frame, because a header holds no umlaut.
            key = response.value(forHTTPHeaderField: "X-EO2-Key").flatMap { $0.removingPercentEncoding }
        }
    }

    /// What a refusal says. A page of a router, or of whatever else answers at this address, has none of it.
    private struct Refusal: Decodable, Sendable {
        @Soft var ok: Bool? = nil
        @Soft var msg: String? = nil
        @Soft var busy: Bool? = nil
        @Soft var starting: Bool? = nil
    }

    private struct CartridgeList: Decodable, Sendable {
        @SoftList var cartridges: [Cartridge]? = nil
    }

    /// The answer, when it is 2xx or a 304 that was asked for (or a 404 after a delete that may have come through before);
    /// else the error.
    private func ask(_ call: Call) async throws -> Reply {
        let request = self.request(for: call)
        var silences = 0
        var refusals = 0
        var wasLost = false
        while true {
            try Task.checkCancellation()
            let reply: Reply
            do {
                let (data, response) = try await session.data(for: request, delegate: NoRedirects())
                guard let http = response as? HTTPURLResponse else { throw FrameError.notAFrame }
                reply = Reply(http, data)
            } catch let error as URLError {
                try Task.checkCancellation()
                switch error.code {
                case .cancelled:
                    throw CancellationError()
                case .networkConnectionLost where !wasLost && call.isRepeated:
                    // The frame closes a connection after 15 quiet seconds, and iOS finds out with the next request.
                    wasLost = true
                    continue
                case .badServerResponse, .cannotParseResponse:
                    throw FrameError.notAFrame
                case .notConnectedToInternet, .cannotFindHost:
                    if await isLocalNetworkRefused() { throw FrameError.networkRefused }
                default:
                    break
                }
                guard call.isRepeated, silences < call.kind.pauses.count else { throw FrameError.noAnswer }
                try await pause(call.kind.pauses[silences])
                silences += 1
                continue
            }

            if (200..<300).contains(reply.status) { return reply }
            if reply.status == 304, call.etag != nil { return reply }
            if reply.status == 404, call.isDoneWhenGone, silences > 0 || wasLost { return reply }
            // A 503 comes before the frame has done anything, so that one is safe for every request.
            let error = FrameClient.problem(status: reply.status, type: reply.type, data: reply.data)
            switch error {
            case .busy, .starting:
                guard refusals < 5 else { throw error }
                refusals += 1
                try await pause(.seconds(min(30, max(0, reply.retryAfter ?? 2))))
            default:
                throw error
            }
        }
    }

    private func request(for call: Call) -> URLRequest {
        var request = URLRequest(url: address.url(call.path, call.query))
        request.httpMethod = call.method
        request.timeoutInterval = call.kind.limit
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag = call.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let body = call.body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setFrameHeaders(pin: call.isForAnybody ? nil : pin)
        return request
    }

    /// What an answer that is not 2xx means. The outbox asks it, too: iOS hands it the answers to the uploads.
    static func problem(status: Int, type: String, data: Data) -> FrameError {
        // A redirect is followed nowhere: what this app asks for, the frame answers itself.
        guard status >= 400 else { return .notAFrame }
        if type.hasPrefix("text/plain"), data.count < 500 {
            // A few refusals are plain text: "no thumbnail", "not found".
            return .refused(status: status, message: String(decoding: data, as: UTF8.self))
        }
        guard type.hasPrefix("application/json"),
              let refusal = try? JSONDecoder().decode(Refusal.self, from: data),
              refusal.ok != nil || refusal.msg != nil else { return .notAFrame }
        switch status {
        case 401: return .pinNeeded
        case 421: return .unknownName
        case 503 where refusal.starting == true: return .starting(phase: nil)       // only /state says the phase
        case 503 where refusal.busy == true: return .busy
        default: return .refused(status: status, message: refusal.msg ?? "")
        }
    }

    // MARK: Reading an answer

    private func change(_ path: String, _ query: [(String, String)]) async throws -> Answer {
        try await agreed(ask(Call(path, query, method: "POST")))
    }

    /// The frame can also say no with status 200.
    private func agreed(_ reply: Reply) async throws -> Answer {
        let answer = try await document(Answer.self, reply)
        if answer.ok == false { throw FrameError.refused(status: reply.status, message: answer.msg ?? "") }
        return answer
    }

    private func fields(_ reply: Reply) async throws -> [String: JSONValue] {
        try await document([String: JSONValue].self, reply)
    }

    /// Not on the actor: a long list would hold up the request of the next tap.
    private nonisolated func document<T: Decodable & Sendable>(_ type: T.Type, _ reply: Reply) async throws -> T {
        guard reply.type.hasPrefix("application/json") else { throw FrameError.notAFrame }
        do {
            return try JSONDecoder().decode(type, from: reply.data)
        } catch {
            throw FrameError.unreadable
        }
    }

    // MARK: The local network

    /// iOS reports a refused local network as "offline", or a name in .local as unknown. Only a connection of the Network
    /// framework knows the reason. Not to be believed while iOS still shows its question (`FindWork.Seconds.doubt`).
    private func isLocalNetworkRefused() async -> Bool {
        guard let number = UInt16(exactly: address.port), let port = NWEndpoint.Port(rawValue: number) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(address.host), port: port, using: .tcp)
        connection.start(queue: .global())
        defer { connection.cancel() }
        for _ in 0..<5 {
            if connection.currentPath?.unsatisfiedReason == .localNetworkDenied { return true }
            // kDNSServiceErr_PolicyDenied: the name was not even looked for.
            if case .waiting(let error) = connection.state, case .dns(let code) = error, code == -65570 { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}

/// The PIN goes to the frame and never on to where an answer points.
private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
