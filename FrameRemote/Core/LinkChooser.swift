import Foundation

/// Which of its addresses answers.
enum LinkChooser {
    typealias Ask = @Sendable (FrameAddress) async throws -> FrameState

    /// Asks the address that answered last, and each of the others after a head start, or at once when one before it fails. The
    /// first answer of this frame wins.
    ///
    /// An answer that is not known to be from this frame (`isSame`) is returned only when no better one came: a frame that got
    /// a new name must stay within reach. So the caller asks `isSame` before the PIN goes there, and `ask` sends none.
    static func choose(_ record: FrameRecord, last: FrameAddress?, headStart: Duration = .milliseconds(700),
                       ask: @escaping Ask) async throws -> (FrameAddress, FrameState) {
        let all = record.addresses, first = all.first { $0 == last } ?? record.home, others = all.filter { $0 != first }

        let result = await withTaskGroup(of: Event.self) { group -> Result<Found, FrameError> in
            var underWay = 1
            var waiting = others[...]
            var stranger: Found?
            var problem = FrameError.noAnswer
            group.addTask { await LinkChooser.outcome(first, ask) }
            if !others.isEmpty { group.addTask { await LinkChooser.wait(headStart) } }

            while underWay > 0, let event = await group.next() {
                switch event {
                case .headStartOver:
                    if waiting.count > 1 { group.addTask { await LinkChooser.wait(headStart) } }
                case .answer(let found):
                    underWay -= 1
                    if isSame(found.state, as: record) {
                        group.cancelAll()
                        return .success(found)
                    }
                    if isAnother(found.state, than: record) {
                        problem = graver(problem, .notAFrame)
                    } else if stranger == nil {
                        stranger = found
                    }
                case .failure(let error):
                    underWay -= 1
                    problem = graver(problem, error)
                }
                // Whatever came, it was not the frame: the next address has its turn.
                if let address = waiting.popFirst() {
                    underWay += 1
                    group.addTask { await LinkChooser.outcome(address, ask) }
                }
            }
            group.cancelAll()
            if let stranger { return .success(stranger) }
            return .failure(problem)
        }
        try Task.checkCancellation()
        let found = try result.get()
        return (found.address, found.state)
    }

    /// By the frame's id, once the record has one: then an answer without an id is not the same. Until then by the name, which is
    /// a label and no proof; a frame that nobody has named says "".
    static func isSame(_ state: FrameState, as record: FrameRecord) -> Bool {
        guard let app = state.app else { return false }
        if let known = record.frameID { return app.id == known }
        let name = app.name ?? ""
        return (name.isEmpty ? FrameRecord.unnamed : name) == record.name
    }

    /// Both ids are known, and they differ: certainly another frame.
    private static func isAnother(_ state: FrameState, than record: FrameRecord) -> Bool {
        guard let id = state.app?.id, let known = record.frameID else { return false }
        return id != known
    }

    private struct Found: Sendable {
        let address: FrameAddress
        let state: FrameState
    }

    private enum Event: Sendable {
        case headStartOver
        case answer(Found)
        case failure(FrameError)
    }

    private static func wait(_ headStart: Duration) async -> Event {
        try? await Task.sleep(for: headStart)
        return .headStartOver
    }

    private static func outcome(_ address: FrameAddress, _ ask: Ask) async -> Event {
        do {
            let state = try await ask(address)
            return .answer(Found(address: address, state: state))
        } catch let error as FrameError {
            return .failure(error)
        } catch {
            return .failure(.noAnswer)
        }
    }

    /// Of two failures the one that tells more: silence is what the address of the other place always gives.
    private static func graver(_ one: FrameError, _ other: FrameError) -> FrameError {
        weight(other) > weight(one) ? other : one
    }

    private static func weight(_ error: FrameError) -> Int {
        switch error {
        case .noAnswer: return 0
        case .networkRefused: return 1
        case .notAFrame, .unreadable: return 2
        case .refused: return 3
        case .unknownName: return 4
        case .pinNeeded, .busy, .starting: return 5
        }
    }
}
