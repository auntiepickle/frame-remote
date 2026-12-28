import CoreGraphics
import Foundation
import Observation

/// Asks for the frame, and does what `FindFlow` wants. A question that stays without an answer is not waited for: on a weak link it may
/// be lost, and the next one goes through. Time only counts while the app is in front.
@MainActor @Observable
final class FindWork {
    /// Every frame has this name at first.
    nonisolated static let usual = FrameAddress(host: "eo2.local")

    enum Seconds {
        static let step = 0.2
        /// Then it is not there.
        static let limit = 8.0
        static let slow = 5.0
        /// After a question that came to nothing.
        static let rest = 1.0
        /// After one that has no answer yet. It may still get one.
        static let again = 2.4
        /// Below iOS's own question, and for a moment after it, everything looks refused.
        static let doubt = 2.0
        /// Between two questions while iOS says no.
        static let refused = 3.0
    }

    var flow = FindFlow()
    /// What hangs on the frame that has answered.
    private(set) var picture: CGImage?
    private(set) var isTaken = false
    /// Not while iOS asks something over the app.
    @ObservationIgnored var isInFront = true

    @ObservationIgnored private let first: FrameAddress
    @ObservationIgnored private let makeAPI: FrameStore.MakeAPI
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private var state: FrameState?
    @ObservationIgnored private var files: [(data: Data, name: String, part: PictureFolder.Part)] = []

    init(first: FrameAddress? = nil, makeAPI: @escaping FrameStore.MakeAPI = { FrameClient(address: $0, pin: $1) },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.first = first ?? FindWork.start
        self.makeAPI = makeAPI
        self.pause = pause
    }

    private static var start: FrameAddress {
        #if DEBUG
        return TestArguments().find ?? usual
        #else
        return usual
        #endif
    }

    /// For a task that starts anew with every `flow.search`: it ends as soon as there is another one.
    func run() async {
        if let search = flow.search {
            picture = nil
            files = []
            await look(search)
        } else if case .found(let frame) = flow.step, picture == nil {
            await hang(frame)
        }
    }

    // MARK: The search

    private func look(_ search: FindFlow.Search) async {
        let address = search.address ?? first
        let isRefused = flow.step == .refused
        /// In seconds: since the start, since the app is in front again, and until the next question.
        var past = 0.0, since = 0.0, rest = isRefused ? Seconds.refused : 0
        var wasAway = false
        var last = FrameError.noAnswer
        var questions: [Question] = []
        defer { questions.forEach { $0.stop() } }

        while !Task.isCancelled {
            if !isInFront {
                wasAway = true
            } else {
                if wasAway {
                    // Whatever was asked before iOS's question, or before the way to its settings, is asked again.
                    wasAway = false
                    since = 0
                    rest = 0
                    questions.removeAll { question in
                        if question.answer?.state != nil { return false }
                        question.stop()
                        return true
                    }
                }
                if let state = questions.compactMap({ $0.answer?.state }).first {
                    self.state = state
                    flow.answered(state, at: address)
                    return
                }
                let errors = questions.compactMap { $0.answer?.error }
                questions.removeAll { $0.answer != nil }
                for error in errors {
                    rest = isRefused ? Seconds.refused : min(rest, Seconds.rest)
                    if isRefused {
                        if error != .networkRefused {
                            flow.goOn()
                            return
                        }
                    } else if isOver(error, since) {
                        flow.failed(error)
                        return
                    } else if error != .networkRefused {
                        last = error
                    }
                }
                // While iOS says no, one at a time will do.
                if rest <= 0, !isRefused || questions.isEmpty {
                    questions.append(Question(makeAPI(address, nil)))
                    rest = Seconds.again
                }
                if !isRefused {
                    if past >= Seconds.limit {
                        flow.failed(last)
                        return
                    }
                    if past >= Seconds.slow, !flow.isSlow { flow.isSlow = true }
                }
                past += Seconds.step
                since += Seconds.step
                if !isRefused || questions.isEmpty { rest -= Seconds.step }
            }
            do { try await pause(.seconds(Seconds.step)) } catch { return }
        }
    }

    /// Nothing is won by asking again.
    private func isOver(_ error: FrameError, _ since: Double) -> Bool {
        switch error {
        case .noAnswer, .starting, .busy: return false
        case .networkRefused: return since >= Seconds.doubt
        case .pinNeeded, .unknownName, .notAFrame, .refused, .unreadable: return true
        }
    }

    // MARK: The picture

    /// First the small one, which any frame has and which needs no PIN; then the wall as it is.
    private func hang(_ frame: FoundFrame) async {
        guard let key = frame.key else { return }
        let api = makeAPI(frame.address, nil)
        await load(.tile(key, t: frame.t), .pictures, key, api)
        if frame.isSharp { await load(.wall(key, stamp: "", width: 540), .walls, key, api) }
    }

    private func load(_ ref: PictureRef, _ part: PictureFolder.Part, _ key: PieceKey, _ api: any FrameAPI) async {
        let (path, query) = ref.request
        guard let new = try? await api.picture(path, query), new.pendingFor == nil else { return }
        // The wall may have gone on.
        if part == .walls, new.key != key { return }
        guard let image = await PictureReader.still(new.data, longest: 960), !Task.isCancelled else { return }
        picture = image
        if part == .walls || ref.isForGood { files.append((data: new.data, name: ref.name, part: part)) }
    }

    // MARK: Yes

    /// To the wall. What this page has loaded goes along, so that the wall begins with it.
    func take(_ model: AppModel) async {
        guard case .found(let frame) = flow.step, !isTaken else { return }
        isTaken = true
        let known = FrameBook().frames, record = frame.record(known)
        let folder = PictureFolder(AppModel.pictures(of: record.id))
        for file in files { await folder.write(file.data, file.name, file.part) }
        if let state, state.app?.starting != true { Kept(frame: record.id).write(state.forKeeping, etag: nil, "state") }
        model.use(record, pin: nil)
        model.getReady(picture)
        if known.isEmpty { model.hasToLearn = true }
        if frame.hasPIN, Keychain.pin(for: record.id) == nil { model.sheet = .pin }
    }
}

/// One question whose answer can be looked at without waiting for it.
@MainActor
private final class Question {
    struct Answer {
        var state: FrameState? = nil
        var error: FrameError? = nil
    }

    private(set) var answer: Answer?
    private var task: Task<Void, Never>?

    init(_ api: any FrameAPI) {
        task = Task { [weak self] in
            let answer = await Question.ask(api)
            self?.answer = answer
        }
    }

    func stop() { task?.cancel() }

    private static func ask(_ api: any FrameAPI) async -> Answer {
        do {
            return Answer(state: try await api.state())
        } catch let error as FrameError {
            return Answer(error: error)
        } catch {
            return Answer(error: .noAnswer)
        }
    }
}
