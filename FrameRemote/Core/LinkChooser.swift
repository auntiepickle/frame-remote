import Foundation

/// Which of the two addresses answers.
enum LinkChooser {
    typealias Ask = @Sendable (FrameAddress) async throws -> FrameState

    /// Asks the address that answered last, and the other one after a head start, or at once when the first one fails. The
    /// first answer of this frame wins.
    ///
    /// An answer that is not known to be from this frame (`isSame`) is returned only when no better one came: a frame that got
    /// a new name must stay within reach. So the caller asks `isSame` before the PIN goes there, and `ask` sends none.
    static func choose(_ record: FrameRecord, last: FrameAddress?, headStart: Duration = .milliseconds(700),
                       ask: @escaping Ask) async throws -> (FrameAddress, FrameState) {
        var addresses = [record.home]
        if let away = record.away, away != record.home { addresses.append(away) }
        if addresses.count == 2, addresses[1] == last { addresses.reverse() }
        let first = addresses[0]
        let second: FrameAddress? = addresses.count == 2 ? addresses[1] : nil

        let result = await withTaskGroup(of: Event.self) { group -> Result<Found, FrameError> in
            var underWay = 1
            var waiting = second
            var stranger: Found?
            var problem = FrameError.noAnswer
            group.addTask { await LinkChooser.outcome(first, ask) }
            if second != nil {
                group.addTask {
                    try? await Task.sleep(for: headStart)
                    return Event.headStartOver
                }
            }

            while underWay > 0, let event = await group.next() {
                switch event {
                case .headStartOver:
                    break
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
                // Whatever came, it was not the frame: the other address has its turn.
                if let address = waiting {
                    waiting = nil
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
