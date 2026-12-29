import CoreGraphics
import Foundation
import Observation

/// Asks for the frame, and does what `FindFlow` wants. A question that stays without an answer is not waited for: on a weak link it may
/// be lost, and the next one goes through. Time only counts while the app is in front.
///
/// Beside its name everything is asked that is known already. When the name does not answer soon, the phone's own network is looked
/// through: a frame that can be reached is not to be missing because of a lost question for its name.
@MainActor @Observable
final class FindWork {
    /// Every frame has this name at first.
    nonisolated static let usual = FrameAddress(host: "eo2.local")

    enum Seconds {
        static let step = 0.2
        /// Then it is not there; but the network is looked through to its end.
        static let limit = 8.0
        /// So long only the name and what is known are asked.
        static let alone = 1.6
        /// So long the network may take. With `alone` that is 20 s.
        static let network = 18.4
        /// Something in it has taken the connection, and has so long to say that it is a frame.
        static let candidate = 5.0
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
    @ObservationIgnored private let known: @MainActor () -> [FrameRecord]
    @ObservationIgnored private let network: HomeNetwork
    @ObservationIgnored private let makeAPI: FrameStore.MakeAPI
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private var state: FrameState?
    @ObservationIgnored private var files: [(data: Data, name: String, part: PictureFolder.Part)] = []

    /// `isAnother`: a new one is looked for, beside those that this phone has. `known`: these, the one in use first.
    init(isAnother: Bool = false, first: FrameAddress? = nil,
         known: @escaping @MainActor () -> [FrameRecord] = { FindWork.frames(FrameBook()) },
         network: HomeNetwork? = nil, makeAPI: @escaping FrameStore.MakeAPI = { FrameClient(address: $0, pin: $1) },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.first = first ?? FindWork.start
        self.known = known
        self.network = network ?? FindWork.home
        self.makeAPI = makeAPI
        self.pause = pause
        flow.isAnother = isAnother
    }

    private static var start: FrameAddress {
        #if DEBUG
        return TestArguments().find ?? usual
        #else
        return usual
        #endif
    }

    private static var home: HomeNetwork {
        #if DEBUG
        let arguments = TestArguments()
        if let only = arguments.network { return HomeNetwork(addresses: { [only] }, knock: HomeNetwork.wifi.knock) }
        // The network of the machine that runs the tests is nobody's home.
        if arguments.find != nil || arguments.host != nil { return .none }
        #endif
        return .wifi
    }

    static func frames(_ book: FrameBook) -> [FrameRecord] {
        let current = book.current?.id, frames = book.frames
        return frames.filter { $0.id == current } + frames.filter { $0.id != current }
    }

    /// Where they may be, each address once, and of each frame the last one first.
    static func addresses(_ frames: [FrameRecord]) -> [FrameAddress] {
        let all = frames.flatMap { frame in [frame.lastAddress].compactMap { $0 } + frame.addresses }
        return all.enumerated().filter { all.firstIndex(of: $0.element) == $0.offset }.map { $0.element }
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

    /// One address that is asked again and again.
    private struct Target {
        let address: FrameAddress
        /// Until the next question.
        var rest = 0.0
        /// Nothing more is to be expected from it.
        var isOut = false
    }

    private func look(_ search: FindFlow.Search) async {
        let isTyped = search.address != nil, isRefused = flow.step == .refused
        /// In seconds, since the start or since the app is in front again.
        var past = 0.0
        /// How long it goes on at least.
        var limit = Seconds.limit
        var wasAway = false
        var last = FrameError.noAnswer
        // Whoever types an address means it, whichever frame is there.
        let leavesOut = flow.isAnother && !isTyped, name = search.address ?? first
        var frames = known()
        // The name, or what was typed, stands first. While iOS says no, that one will do.
        var start = [Target(address: name)]
        if !isTyped, !isRefused {
            // Those that are left out are asked only while the phone does not know their ids.
            FindWork.add(FindWork.addresses(leavesOut ? frames.filter { $0.frameID == nil } : frames), to: &start)
        }
        var targets = start
        if isRefused { targets[0].rest = Seconds.refused }
        var questions: [Question] = []
        var scan: NetworkScan?
        var scanEnd = 0.0
        /// The network need not be looked through: the frame is there, or iOS does not allow it yet.
        var isThere = false, isDoubtful = false
        /// Something has answered to the name, whatever it is.
        var hasNameSpoken = false
        defer {
            questions.forEach { $0.stop() }
            scan?.stop()
        }

        while !Task.isCancelled {
            if !isInFront {
                if !wasAway {
                    // Nothing goes on behind other apps. What has answered stays.
                    wasAway = true
                    scan?.stop()
                    scan = nil
                    scanEnd = 0
                    questions.forEach { $0.stop() }
                }
            } else {
                if wasAway {
                    // Whatever was asked before iOS's question, or before the way to its settings, is asked again.
                    wasAway = false
                    past = 0
                    limit = Seconds.limit
                    last = .noAnswer
                    isThere = false
                    isDoubtful = false
                    hasNameSpoken = false
                    flow.isSlow = false
                    questions.removeAll { $0.answer?.state == nil }
                    targets = start
                    FindWork.add(questions.map { $0.address }, to: &targets)
                }
                for address in scan?.takeOpen() ?? [] {
                    FindWork.add([address], to: &targets)
                    limit = max(limit, past + Seconds.candidate)
                }
                for (at, target) in targets.enumerated() where !target.isOut {
                    let states = questions.filter { $0.address == target.address }.compactMap { $0.answer?.state }
                    guard let state = states.first else { continue }
                    if at == 0 {
                        hasNameSpoken = true
                        isDoubtful = false
                    }
                    if leavesOut {
                        // iOS lets the app through, and this may be one that the phone has already.
                        if isRefused {
                            flow.goOn()
                            return
                        }
                        let one = FoundFrame(state, at: target.address)
                        one.teach(&frames)
                        switch one.kind(frames) {
                        case .known:
                            targets[at].isOut = true
                            continue
                        case .unclear:
                            // Until the known one has told its id. If it never does, this one is not offered.
                            continue
                        case .new:
                            break
                        }
                    }
                    self.state = state
                    flow.answered(state, at: target.address, usual: hasNameSpoken ? nil : name, isByNumber: at > 0)
                    return
                }

                let failed = questions.compactMap { question in question.answer?.error.map { (address: question.address, error: $0) } }
                questions.removeAll { $0.answer?.error != nil }
                for (address, error) in failed {
                    guard let at = targets.firstIndex(where: { $0.address == address }) else { continue }
                    targets[at].rest = isRefused ? Seconds.refused : min(targets[at].rest, Seconds.rest)
                    let isLast = isOver(error, past)
                    // Only what the name says is told: of the others nobody knows whether they are the frame's at all.
                    if at > 0 {
                        if isLast, error != .networkRefused { targets[at].isOut = true }
                        continue
                    }
                    isDoubtful = error == .networkRefused
                    if error != .networkRefused, error != .noAnswer { hasNameSpoken = true }
                    if isRefused {
                        if error != .networkRefused {
                            flow.goOn()
                            return
                        }
                    } else if isLast, isTyped || error == .networkRefused {
                        flow.failed(error)
                        return
                    } else if error != .networkRefused {
                        last = error
                        targets[at].isOut = isLast
                        // One that has to wait does not say which one it is.
                        if leavesOut { continue }
                        if case .starting = error { isThere = true }
                        if error == .busy { isThere = true }
                    }
                }

                if !isTyped, !isRefused, !isThere, !isDoubtful, scan == nil, scanEnd == 0, past >= Seconds.alone || targets[0].isOut {
                    let others = network.addresses().filter { address in !targets.contains { $0.address == address } }
                    if !others.isEmpty { scan = NetworkScan(others, network) }
                    scanEnd = past + Seconds.network
                }
                let isScanning = scan != nil && scan?.isOver == false && past < scanEnd
                if !isRefused, !isScanning, past >= limit || targets.allSatisfy({ $0.isOut }) {
                    flow.failed(last)
                    return
                }

                for at in targets.indices where !targets[at].isOut {
                    // It has answered already, and waits for the others.
                    if questions.contains(where: { $0.address == targets[at].address && $0.answer?.state != nil }) { continue }
                    if targets[at].rest <= 0, !isRefused || questions.isEmpty {
                        questions.append(Question(targets[at].address, makeAPI(targets[at].address, nil)))
                        targets[at].rest = Seconds.again
                    }
                    if !isRefused || questions.isEmpty { targets[at].rest -= Seconds.step }
                }
                if !isRefused, past >= Seconds.slow, !flow.isSlow { flow.isSlow = true }
                past += Seconds.step
            }
            do { try await pause(.seconds(Seconds.step)) } catch { return }
        }
    }

    private static func add(_ addresses: [FrameAddress], to targets: inout [Target]) {
        for address in addresses where !targets.contains(where: { $0.address == address }) { targets.append(Target(address: address)) }
    }

    /// Nothing is won by asking again.
    private func isOver(_ error: FrameError, _ past: Double) -> Bool {
        switch error {
        case .noAnswer, .starting, .busy: return false
        case .networkRefused: return past >= Seconds.doubt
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

    let address: FrameAddress
    private(set) var answer: Answer?
    private var task: Task<Void, Never>?

    init(_ address: FrameAddress, _ api: any FrameAPI) {
        self.address = address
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
