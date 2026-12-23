import BackgroundTasks
import Foundation
import Observation

/// Brings the photos to the frame, in background sessions that go on when the app is left.
///
/// No photo sets out before the frame has answered and is the right one: at the same address on another network something else may
/// listen, and would get a private photo and the PIN. Until then a photo is `.waiting` and has no task.
///
/// All that is worth keeping lies in OutboxFiles; this can be made anew at any time. Call `refresh()` when the app starts or comes
/// to the front, and when the frame answers again after a silence: only that sends what waits.
@MainActor @Observable
final class Outbox {
    typealias MakeAPI = (FrameAddress, String?) -> any FrameAPI
    typealias MakeSession = (String, any URLSessionDelegate) -> URLSession

    private(set) var items: [Outgoing]
    private var sent: [UUID: Int64] = [:]
    /// Since the last time that nothing was under way: what has arrived meanwhile counts in `progress`, or it would jump back.
    private var batch: Set<UUID> = []

    private let files: OutboxFiles
    private let book: FrameBook
    private let makeAPI: MakeAPI
    private let pin: (UUID) -> String?
    private let makeSession: MakeSession
    private let pause: (Duration) async throws -> Void
    private let planLook: (Bool) -> Void
    private let events: AsyncStream<UploadEvent>.Continuation

    @ObservationIgnored private var sessions: [String: URLSession] = [:]
    @ObservationIgnored private var running: [UUID: Running] = [:]
    @ObservationIgnored private var tries: [UUID: Int] = [:]
    /// Photos for which there was no room in the outbox: they are only here, to say so.
    @ObservationIgnored private var homeless: Set<UUID> = []
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var isRefreshWanted = false
    /// Photos about which the frame is being asked just now, by `take` or by `refresh`, and who waits for the end of that.
    @ObservationIgnored private var settling: Set<UUID> = []
    @ObservationIgnored private var settled: [UUID: [CheckedContinuation<Void, Never>]] = [:]
    /// What iOS said of a photo, until somebody has looked at it.
    @ObservationIgnored private var endings: [UUID: UploadEvent.Ending] = [:]
    /// Photos that the frame has refused once in a way that can be a mistake of its own.
    @ObservationIgnored private var refusedOnce: Set<UUID> = []
    /// Counted up with every other network: an answer from the one before proves nothing in this one.
    @ObservationIgnored private var network = 0
    /// The sessions whose events are all in, and who waits for that.
    @ObservationIgnored private var through: Set<String> = []
    @ObservationIgnored private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]

    private struct Running {
        let session: String
        let task: URLSessionTask

        func isSame(as mark: UploadEvent.Mark) -> Bool { session == mark.session && task.taskIdentifier == mark.number }
    }

    private enum Words {
        static let noAnswer = "Can't reach the frame."
        static let pin = "The frame asks for its PIN."
        static let unknownName = "The frame does not accept this address yet. Open the app once at home."
        static let forgotten = "This frame is no longer in the app."
        static let gone = "The photo is no longer there."
        static let noRoom = "There is no room for it on this iPhone."
        static let refused = "The frame did not take it."
    }

    /// What came of asking for the frame.
    private enum Found {
        case frame(any FrameAPI, FrameState)
        /// It is there and says no; these are the words.
        case refused(String)
        /// Silence, another frame, or something else: at home the right one answers again.
        case nobody
    }

    /// The last four are there for the tests. `planLook` gets whether something waits.
    init(files: OutboxFiles = OutboxFiles(), book: FrameBook = FrameBook(), makeAPI: @escaping MakeAPI,
         pin: @escaping (UUID) -> String? = { Keychain.pin(for: $0) },
         makeSession: @escaping MakeSession = {
             URLSession(configuration: UploadRequest.configuration($0), delegate: $1, delegateQueue: nil)
         },
         pause: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         planLook: @escaping (Bool) -> Void = { Outbox.askForLook($0) }) {
        let (stream, events) = AsyncStream.makeStream(of: UploadEvent.self)
        self.files = files
        self.book = book
        self.makeAPI = makeAPI
        self.pin = pin
        self.makeSession = makeSession
        self.pause = pause
        self.planLook = planLook
        self.events = events
        files.removeUnfinished()
        items = files.items()
        // One after the other: "all events are in" must come after the work that the events before it make.
        Task { [weak self] in
            for await event in stream { await self?.take(event) }
        }
    }

    // MARK: What the screens use

    /// Of all that is under way, 0 to 1. nil: nothing is.
    var progress: Double? {
        guard items.contains(where: { $0.isUnderWay }) else { return nil }
        var total = 0.0, done = 0.0
        for item in items {
            if item.isUnderWay {
                total += Double(item.bytes)
                done += min(Double(item.bytes), Double(sent[item.id] ?? 0))
            } else if case .saved = item.step, batch.contains(item.id) {
                total += Double(item.bytes)
                done += Double(item.bytes)
            }
        }
        return total > 0 ? done / total : 0
    }

    /// `first` is for the first of them, the others are only kept. Copies the files.
    func add(_ files: [URL], album: String, first: PutUp, frame: UUID) {
        beginBatch()
        let now = Date()
        for (number, file) in files.enumerated() {
            let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            // A little apart, so that they keep their order.
            var item = Outgoing(frame: frame, name: Outgoing.name(for: file, at: now), album: album, bytes: bytes,
                                putUp: number == 0 ? first : .notNow, addedAt: now.addingTimeInterval(Double(number) / 1000))
            if let objection = UploadRequest.objection(to: item) { item.step = .failed(objection) }
            do {
                try self.files.add(item, file: file)
            } catch {
                item.step = .failed(Words.noRoom)
                homeless.insert(item.id)
            }
            batch.insert(item.id)
            items.append(item)
        }
        // At once, because the app may be left before the frame has answered.
        planNextLook()
        Task { await sendWaiting() }
    }

    /// "Try again", for one that failed. Its 15 minutes begin anew.
    func again(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .failed = items[index].step else { return }
        if let objection = files.file(of: id) == nil ? Words.gone : UploadRequest.objection(to: items[index]) {
            return set(id, .failed(objection))
        }
        beginBatch()
        batch.insert(id)
        tries[id] = nil
        refusedOnce.remove(id)
        items[index].addedAt = Date()
        set(id, .waiting)
        planNextLook()
        Task { await sendWaiting() }
    }

    /// Also for one that has arrived or failed: takes it off the list. What is on the frame stays there.
    func stop(_ id: UUID) {
        guard let item = self.item(id) else { return }
        let wasUnderWay = item.step == .sending
        running.removeValue(forKey: id)?.task.cancel()
        forget(id)
        planNextLook()
        guard wasUnderWay, let record = self.record(item.frame) else { return }
        Task {
            // An older frame keeps what came of it. Give it the time to notice that no more comes.
            try? await pause(.seconds(3))
            guard case .frame(let api, let state) = await reach(record), !state.takesUploadsOnce else { return }
            _ = await findWhole(item, api)
        }
    }

    /// `record.lastAddress` is another one now. A task cannot be sent elsewhere, so the unfinished ones are made again.
    func addressChanged(of frame: UUID) {
        guard let address = record(frame)?.uploadAddress else { return }
        takeBack { item, task in item.frame == frame && !address.isAddress(of: task.originalRequest?.url) }
    }

    /// The phone is in another network: what has set out is taken back, because something else may listen there at the same
    /// address. It sets out again when the frame has answered. Only while the app runs can anybody notice.
    func networkChanged() {
        network += 1
        takeBack { _, _ in true }
    }

    private func takeBack(where isWanted: (Outgoing, URLSessionTask) -> Bool) {
        for item in items where item.step == .sending {
            guard let task = running[item.id]?.task, isWanted(item, task) else { continue }
            running[item.id] = nil
            set(item.id, .waiting)
            task.cancel()
        }
        planNextLook()
        Task { await sendWaiting() }
    }

    /// Reads the files anew, takes up the tasks that iOS still has, and sends what has none if the frame answers.
    func refresh() async {
        // One that comes while another is at work is not lost: the frame may have come back just after that one asked for it.
        isRefreshWanted = true
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        while isRefreshWanted {
            isRefreshWanted = false
            await refreshOnce()
        }
    }

    /// iOS lets the app look, in the background, whether the frame is back. When, and whether at all, is for iOS to say.
    func look() async {
        // First of all, because iOS may end this before the frame has answered.
        planNextLook()
        await refresh()
    }

    private func refreshOnce() async {
        readAnew()
        await takeUpTasks(of: UploadRequest.appSession)
        // Only if there is need to: this session belongs to the share sheet, while that is open.
        if items.contains(where: { $0.step == .sending && running[$0.id] == nil }) {
            await takeUpTasks(of: UploadRequest.shareSession)
        }
        for id in items.filter({ $0.step == .sending }).map({ $0.id }) {
            guard running[id] == nil, item(id)?.step == .sending, !settling.contains(id) else { continue }
            await settle(id) { await lost(id) }
        }
        for id in items.filter({ $0.isToBeHung }).map({ $0.id }) where !settling.contains(id) {
            await settle(id) { await hang(id) }
        }
        await sendWaiting()
    }

    /// iOS woke the app because the session of this id is through, the app's own or the share sheet's. Returns when everything
    /// that follows from it is done: after that iOS may stop the app at any moment.
    func finishEvents(for sessionID: String) async {
        _ = session(sessionID)
        if through.remove(sessionID) != nil { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiting[sessionID, default: []].append($0) }
        } onCancel: {
            Task { @MainActor in self.release(sessionID) }
        }
    }

    // MARK: Sending

    private func sendWaiting() async {
        for frame in Set(items.filter { $0.step == .waiting }.map { $0.frame }) {
            for item in items where item.frame == frame && item.step == .waiting && item.isTooOld {
                set(item.id, .failed(Words.noAnswer))
            }
            guard items.contains(where: { $0.frame == frame && $0.step == .waiting }) else { continue }
            var found = Found.refused(Words.forgotten)
            let asked = record(frame)
            let network = self.network
            if let asked { found = await reachWithPIN(asked) }
            // All at once, not one after the other: iOS makes each task that is begun in the background wait longer than the last.
            for item in items where item.frame == frame && item.step == .waiting && running[item.id] == nil {
                // Its answer is being read just now, and may say that it is there.
                if settling.contains(item.id) { continue }
                switch found {
                case .nobody: break
                case .refused(let words): set(item.id, .failed(words))
                case .frame:
                    // Another address or network meanwhile has not shown yet who is there; `takeBack` has asked anew.
                    if let asked, isStill(asked, network) { begin(item, for: asked) }
                }
            }
        }
        planNextLook()
    }

    /// Asks for the frame, and then whether it takes the PIN: it would say so before it reads the body (UploadRequest.objection).
    private func reachWithPIN(_ record: FrameRecord) async -> Found {
        let found = await reach(record)
        guard case .frame(let api, let state) = found, state.app?.pinSet == true else { return found }
        do {
            _ = try await api.settings()
            return found
        } catch FrameError.pinNeeded {
            return .refused(Words.pin)
        } catch {
            return .nobody
        }
    }

    /// Only for an address at which the frame has just answered.
    private func begin(_ item: Outgoing, for record: FrameRecord, after seconds: Double? = nil) {
        guard let file = files.file(of: item.id) else { return set(item.id, .failed(Words.gone)) }
        let request = UploadRequest.make(to: record.uploadAddress, pin: pin(record.id), for: item)
        let task = session(UploadRequest.appSession).uploadTask(with: request, fromFile: file)
        // By this the photo is known again when the app was closed meanwhile.
        task.taskDescription = item.id.uuidString
        task.countOfBytesClientExpectsToSend = Int64(item.bytes)
        if let seconds { task.earliestBeginDate = Date(timeIntervalSinceNow: seconds) }
        running[item.id] = Running(session: UploadRequest.appSession, task: task)
        sent[item.id] = 0
        set(item.id, .sending)
        task.resume()
    }

    private func session(_ id: String) -> URLSession {
        if let session = sessions[id] { return session }
        let events = self.events
        let session = makeSession(id, UploadEvents(session: id) { events.yield($0) })
        sessions[id] = session
        return session
    }

    private func takeUpTasks(of sessionID: String) async {
        for task in await session(sessionID).allTasks {
            guard let id = task.taskDescription.flatMap({ UUID(uuidString: $0) }), running[id] == nil, item(id) != nil,
                  task.state == .running || task.state == .suspended else { continue }
            running[id] = Running(session: sessionID, task: task)
            sent[id] = task.countOfBytesSent
            set(id, .sending)
        }
    }

    // MARK: What came of it

    private func take(_ event: UploadEvent) async {
        switch event {
        case .sent(let id, let mark, let bytes):
            if running[id]?.isSame(as: mark) == true { sent[id] = bytes }
        case .through(let sessionID):
            if waiting[sessionID] == nil { through.insert(sessionID) } else { release(sessionID) }
            if sessionID == UploadRequest.shareSession {
                // It is only ever opened to hear this.
                sessions.removeValue(forKey: sessionID)?.finishTasksAndInvalidate()
            }
        case .ended(let id, let mark, let ending):
            // Of a task that has another one in its place by now.
            if let now = running[id], !now.isSame(as: mark) { return }
            running[id] = nil
            endings[id] = ending
            // `refresh` may be asking the frame what became of this photo. It looks here before it sends it again; what it leaves
            // is done below. Waiting for it keeps `finishEvents` from returning too soon.
            while settling.contains(id) {
                await withCheckedContinuation { settled[id, default: []].append($0) }
            }
            guard let left = endings.removeValue(forKey: id) else { return }
            if self.item(id) == nil { readAnew() }           // the share sheet's
            guard let item = self.item(id), item.isUnderWay, running[id] == nil else { return }
            await settle(id) { await ended(item, left) }
            planNextLook()
        }
    }

    /// One at a time for each photo.
    private func settle(_ id: UUID, _ work: () async -> Void) async {
        settling.insert(id)
        await work()
        settling.remove(id)
        for one in settled.removeValue(forKey: id) ?? [] { one.resume() }
    }

    private func ended(_ item: Outgoing, _ ending: UploadEvent.Ending) async {
        guard let status = ending.status else {
            // Taken back by `takeBack`, and to be sent again; every other cancelled one is a photo that is not there yet.
            if ending.error == .cancelled, item.step == .waiting { return }
            return await lost(item.id)
        }
        guard (200..<300).contains(status) else {
            switch FrameClient.problem(status: status, type: ending.type, data: ending.data) {
            case .busy, .starting:
                if item.step == .waiting { return }         // taken back
                guard let record = self.record(item.frame), !item.isTooOld else { return set(item.id, .failed(Words.noAnswer)) }
                if record.uploadAddress.isAddress(of: ending.url) {
                    // With "uploadonce" the frame may still hold on to a try whose link broke without a word, for up to a minute.
                    // It reads all of the photo before it says so: hence not too often.
                    begin(item, for: record, after: max(15, ending.retryAfter ?? 15))
                } else {
                    waitAgain(item.id)
                }
            case .pinNeeded: set(item.id, .failed(Words.pin))
            case .unknownName: set(item.id, .failed(Words.unknownName))
            case .refused(let status, let message):
                // A first try that broke off can take the file of the second one away under the frame's hands, and that says 415,
                // too. What the frame cannot show has not set out at all.
                if status == 415, refusedOnce.insert(item.id).inserted { return await lost(item.id) }
                // Cut on its way: nothing was kept. `lost` counts the tries.
                if status == 400, tries[item.id, default: 0] < 5 { return await lost(item.id) }
                set(item.id, .failed(message.isEmpty ? Words.refused : message))
            default: set(item.id, .waiting)             // something else answered in the frame's place
            }
            return
        }
        guard let answer = try? JSONDecoder().decode(Uploaded.self, from: ending.data) else {
            return set(item.id, .waiting)
        }
        guard let key = answer.saved?.first else {
            return set(item.id, .failed(answer.failed?.first?.error ?? answer.msg ?? Words.refused))
        }
        if !key.hasSuffix("/" + item.name), let record = self.record(item.frame),
           case .frame(let api, _) = await reach(record) {
            // The name was taken, so iOS had sent it before: what came of that is there as well, cut or whole.
            await arrived(item, await findWhole(item, api) ?? key)
        } else {
            await arrived(item, key)
        }
    }

    /// No answer: the photo may be on the frame, or a part of it, or nothing. The frame has to say which.
    private func lost(_ id: UUID) async {
        guard let item = self.item(id) else { return }
        guard !item.isTooOld else { return set(id, .failed(Words.noAnswer)) }
        guard let record = self.record(item.frame) else { return set(id, .failed(Words.forgotten)) }
        let network = self.network
        let found = await reach(record)
        if await hasEnded(id) { return }
        switch found {
        case .nobody:
            return set(id, .waiting)
        case .refused(let words):
            return set(id, .failed(words))
        case .frame(let api, let state):
            if !state.takesUploadsOnce, let key = await findWhole(item, api) { return await arrived(item, key) }
            if await hasEnded(id) { return }
        }
        // There was a wait: it may have been stopped, or the frame may have another address.
        guard let now = self.item(id), now.isUnderWay, running[id] == nil else { return }
        guard isStill(record, network) else { return waitAgain(id) }
        // The frame is there, and still it does not work.
        tries[id, default: 0] += 1
        guard tries[id, default: 0] <= 5 else { return set(id, .failed(Words.noAnswer)) }
        begin(now, for: record)
    }

    /// The answer came after all, while the frame was being asked.
    private func hasEnded(_ id: UUID) async -> Bool {
        guard let ending = endings.removeValue(forKey: id), ending.status != nil,
              let item = self.item(id), item.isUnderWay else { return false }
        await ended(item, ending)
        return true
    }

    /// Whether what this frame has answered still holds.
    private func isStill(_ record: FrameRecord, _ network: Int) -> Bool {
        network == self.network && self.record(record.id)?.uploadAddress == record.uploadAddress
    }

    /// The frame has another address by now, or the phone another network: first it has to show again that it is the frame.
    private func waitAgain(_ id: UUID) {
        set(id, .waiting)
        Task { await sendWaiting() }
    }

    /// The photo on the frame, by its name in any album, also with the "-2" that the frame puts behind a name that is taken. An
    /// older frame keeps a photo that was cut on its way as if it were whole, so only the right size counts. All but one are
    /// deleted: nobody but this phone makes such names.
    private func findWhole(_ item: Outgoing, _ api: any FrameAPI) async -> PieceKey? {
        guard case .new(let library, etag: _)? = try? await api.library(etag: nil) else { return nil }
        let copies = library.pieces.filter { item.isName(of: $0.key) }
        let whole = copies.first { $0.size == nil || $0.size == item.bytes }
        for copy in copies where copy.key != whole?.key { try? await api.delete(copy.key) }
        return whole?.key
    }

    private func arrived(_ item: Outgoing, _ key: PieceKey) async {
        guard self.item(item.id)?.isUnderWay == true else { return }        // stopped meanwhile
        set(item.id, .saved(key))
        files.removeFile(of: item.id)
        await hang(item.id)
    }

    /// Of one that has arrived. Until this is written down it is still open, and `refresh` does it if the app is stopped here.
    private func hang(_ id: UUID) async {
        guard let item = self.item(id), item.isToBeHung, case .saved(let key) = item.step else { return }
        let hangs = await putUp(item, key)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        // Where it does not hang, the screens can offer "Hang now".
        if hangs { items[index].hasHung = true } else { items[index].putUp = .notNow }
        try? files.update(items[index])
    }

    private func putUp(_ item: Outgoing, _ key: PieceKey) async -> Bool {
        guard item.addedAt.timeIntervalSinceNow > -900, let record = self.record(item.frame),
              case .frame(let api, let state) = await reach(record) else { return false }
        var seconds: Int?
        if case .until(let end) = item.putUp {
            let left = Int(end.timeIntervalSinceNow)
            guard left > 0 else { return false }
            if state.app?.can?.contains("showfor") == true { seconds = left }
        }
        return (try? await api.show(key, seconds: seconds)) != nil
    }

    // MARK: Small things

    /// The frame at its address, asked without the PIN first.
    private func reach(_ record: FrameRecord) async -> Found {
        do {
            let state = try await makeAPI(record.uploadAddress, nil).state()
            guard LinkChooser.isSame(state, as: record) else { return .nobody }
            return .frame(makeAPI(record.uploadAddress, pin(record.id)), state)
        } catch FrameError.unknownName {
            return .refused(Words.unknownName)
        } catch {
            return .nobody
        }
    }

    private func planNextLook() {
        planLook(items.contains { $0.step == .waiting })
    }

    /// One request at a time: a new one takes the place of the last.
    nonisolated static func askForLook(_ isWaiting: Bool) {
        guard isWaiting else { return BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: UploadRequest.look) }
        let request = BGAppRefreshTaskRequest(identifier: UploadRequest.look)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 900)
        // Refused where the owner has turned it off, and in the simulator: then the photo goes when the app is opened.
        try? BGTaskScheduler.shared.submit(request)
    }

    private func item(_ id: UUID) -> Outgoing? { items.first { $0.id == id } }

    private func record(_ id: UUID) -> FrameRecord? { book.frames.first { $0.id == id } }

    private func set(_ id: UUID, _ step: Outgoing.Step) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].step = step
        try? files.update(items[index])
    }

    private func beginBatch() {
        if !items.contains(where: { $0.isUnderWay }) { batch = [] }
    }

    private func forget(_ id: UUID) {
        files.remove(id)
        items.removeAll { $0.id == id }
        sent[id] = nil
        tries[id] = nil
        refusedOnce.remove(id)
        endings[id] = nil
        batch.remove(id)
        homeless.remove(id)
    }

    /// The files are right, and this only shows them. What arrived is told for a day.
    private func readAnew() {
        let found = files.items() + items.filter { homeless.contains($0.id) }
        items = found.sorted { $0.addedAt < $1.addedAt }
        for item in items {
            if case .saved = item.step, item.isTooOld { forget(item.id) }
        }
    }

    private func release(_ sessionID: String) {
        for one in waiting.removeValue(forKey: sessionID) ?? [] { one.resume() }
    }
}

private extension Outgoing {
    var isUnderWay: Bool { step == .waiting || step == .sending }

    var isToBeHung: Bool {
        if case .saved = step { return putUp != .notNow && !hasHung } else { return false }
    }

    /// For as long as a photo waits for its frame.
    var isTooOld: Bool { addedAt.timeIntervalSinceNow < -86400 }

    func isName(of key: PieceKey) -> Bool {
        guard let file = key.split(separator: "/").last.map({ String($0) }) else { return false }
        if file == name { return true }
        let ending = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension + "-"
        guard file.hasPrefix(stem), file.hasSuffix("." + ending), file.count > stem.count + ending.count + 1 else { return false }
        return file.dropFirst(stem.count).dropLast(ending.count + 1).allSatisfy { $0.isASCII && $0.isNumber }
    }
}

private extension FrameRecord {
    var uploadAddress: FrameAddress { lastAddress ?? home }
}

private extension FrameAddress {
    func isAddress(of url: URL?) -> Bool { url?.host() == host && url?.port == port }
}

private extension FrameState {
    var takesUploadsOnce: Bool { app?.can?.contains("uploadonce") == true }
}

private enum UploadEvent: Sendable {
    /// Which task it was: another session can have the same number.
    struct Mark: Sendable {
        let session: String
        let number: Int
    }

    struct Ending: Sendable {
        /// nil: there was no answer, and `error` says why.
        let status: Int?
        let type: String
        let retryAfter: Double?
        let data: Data
        let error: URLError.Code?
        /// Where it was sent.
        let url: URL?
    }

    case sent(UUID, Mark, Int64)
    case ended(UUID, Mark, Ending)
    case through(String)
}

/// Hears what iOS says about one session, on a queue of iOS's own, and hands it on.
private final class UploadEvents: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let session: String
    private let send: @Sendable (UploadEvent) -> Void
    private let lock = NSLock()
    private var bodies: [Int: Data] = [:]

    init(session: String, send: @escaping @Sendable (UploadEvent) -> Void) {
        self.session = session
        self.send = send
    }

    private func mark(_ task: URLSessionTask) -> UploadEvent.Mark {
        UploadEvent.Mark(session: session, number: task.taskIdentifier)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // The frame's answer is short, and nothing else is of interest.
        lock.withLock {
            if bodies[dataTask.taskIdentifier, default: Data()].count < 65536 {
                bodies[dataTask.taskIdentifier, default: Data()].append(data)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        guard let id = task.taskDescription.flatMap({ UUID(uuidString: $0) }) else { return }
        send(.sent(id, mark(task), totalBytesSent))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let data = lock.withLock { bodies.removeValue(forKey: task.taskIdentifier) } ?? Data()
        guard let id = task.taskDescription.flatMap({ UUID(uuidString: $0) }) else { return }
        let response = task.response as? HTTPURLResponse
        // A refusal counts also when the connection broke behind it: the frame does not read the rest of the body.
        let status = response.map { $0.statusCode }.flatMap { error == nil || $0 >= 400 ? $0 : nil }
        let ending = UploadEvent.Ending(
            status: status, type: (response?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased(),
            retryAfter: response?.value(forHTTPHeaderField: "Retry-After").flatMap { Double($0) }, data: data,
            error: error.map { ($0 as? URLError)?.code ?? .unknown }, url: task.originalRequest?.url)
        send(.ended(id, mark(task), ending))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        send(.through(self.session))
    }
}
