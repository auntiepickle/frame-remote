import Foundation

/// The one queue of all pictures. The frame draws two at a time, and the link carries little: so no more than two are under way, what is
/// in sight goes first, and whoever is cancelled while waiting leaves the queue without having asked.
@MainActor
final class PictureQueue {
    static let width = 2

    private struct Waiting {
        let id: Int
        let name: String
        let isUrgent: Bool
        let order: Int
        let turn: CheckedContinuation<Void, any Error>

        /// Of equals the one that came first.
        func goes(before other: Waiting) -> Bool {
            if isUrgent != other.isUrgent { return isUrgent }
            if order != other.order { return order < other.order }
            return id < other.id
        }
    }

    private var waiting: [Waiting] = []
    /// Those under way, and whether somebody waits for each.
    private var running: [String: Bool] = [:]
    private var lastID = 0

    var waitingCount: Int { waiting.count }
    var runningCount: Int { running.count }
    /// Nothing is under way or waits that somebody wants to see.
    var isCalm: Bool { !waiting.contains { $0.isUrgent } && !running.values.contains(true) }
    /// Called when somebody wants to see something: whoever uses the link quietly makes way.
    var onUrgent: (() -> Void)?

    /// Does the work when its turn has come. The same name never runs twice at once: the second one waits, and finds in memory what the
    /// first one brought. A lower `order` goes first.
    func run<T>(_ name: String, isUrgent: Bool, order: Int, _ work: @MainActor () async throws -> T) async throws -> T {
        try await turn(name, isUrgent, order)
        defer {
            running[name] = nil
            goOn()
        }
        try Task.checkCancellation()
        return try await work()
    }

    /// When this returns, `name` stands in `running`.
    private func turn(_ name: String, _ isUrgent: Bool, _ order: Int) async throws {
        try Task.checkCancellation()
        lastID += 1
        let id = lastID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (turn: CheckedContinuation<Void, any Error>) in
                waiting.append(Waiting(id: id, name: name, isUrgent: isUrgent, order: order, turn: turn))
                if isUrgent { onUrgent?() }
                goOn()
            }
        } onCancel: {
            Task { @MainActor in self.giveUp(id) }
        }
    }

    private func goOn() {
        while running.count < PictureQueue.width {
            let free = waiting.filter { running[$0.name] == nil }
            guard let next = free.min(by: { $0.goes(before: $1) }) else { return }
            waiting.removeAll { $0.id == next.id }
            running[next.name] = next.isUrgent
            next.turn.resume()
        }
    }

    /// Too late for one whose turn has come: that one sees by itself that it was cancelled.
    private func giveUp(_ id: Int) {
        guard let at = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: at).turn.resume(throwing: CancellationError())
    }
}
