import Foundation

/// The one queue of all pictures. The frame draws two at a time, and the link carries little: so no more than two are under way, what is
/// in sight goes first, and whoever is cancelled while waiting leaves the queue without having asked.
///
/// Clips in sight stand between the pictures that somebody waits for and those for later: one at a time, only while nobody waits for a
/// picture, and dropped as soon as somebody does. What comes for later goes on beside them.
@MainActor
final class PictureQueue {
    static let width = 2

    enum Rank: Int { case urgent, clip, later }

    private struct Waiting {
        let id: Int
        let name: String
        let rank: Rank
        let order: Int
        let turn: CheckedContinuation<Void, any Error>

        /// Of equals the one that came first.
        func goes(before other: Waiting) -> Bool {
            if rank != other.rank { return rank.rawValue < other.rank.rawValue }
            if order != other.order { return order < other.order }
            return id < other.id
        }
    }

    private var waiting: [Waiting] = []
    /// Those under way.
    private var running: [String: Rank] = [:]
    /// How to end each clip that is under way for a tile in sight.
    private var drops: [Int: () -> Void] = [:]
    private var lastID = 0

    var waitingCount: Int { waiting.count }
    var runningCount: Int { running.count }
    /// Nothing is under way or waits that somebody wants to see.
    var isCalm: Bool { !waiting.contains { $0.rank == .urgent } && !running.values.contains(.urgent) }
    /// Called when somebody wants to see something: whoever uses the link quietly makes way.
    var onUrgent: (() -> Void)?

    /// Does the work when its turn has come. The same name never runs twice at once: the second one waits, and finds in memory what the
    /// first one brought. A lower `order` goes first.
    func run<T>(_ name: String, isUrgent: Bool, order: Int, _ work: @MainActor () async throws -> T) async throws -> T {
        try await run(name, isUrgent ? .urgent : .later, order: order, work)
    }

    func run<T>(_ name: String, _ rank: Rank, order: Int, _ work: @MainActor () async throws -> T) async throws -> T {
        try await turn(name, rank, order)
        defer {
            running[name] = nil
            goOn()
        }
        try Task.checkCancellation()
        return try await work()
    }

    /// Ends with a CancellationError when `dropClips` is called meanwhile. Whoever still wants it asks again.
    func droppable<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let task = Task { try await work() }
        lastID += 1
        let id = lastID
        drops[id] = { task.cancel() }
        defer { drops[id] = nil }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    func dropClips() { for drop in drops.values { drop() } }

    /// When this returns, `name` stands in `running`.
    private func turn(_ name: String, _ rank: Rank, _ order: Int) async throws {
        try Task.checkCancellation()
        lastID += 1
        let id = lastID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (turn: CheckedContinuation<Void, any Error>) in
                waiting.append(Waiting(id: id, name: name, rank: rank, order: order, turn: turn))
                if rank == .urgent {
                    onUrgent?()
                    dropClips()
                }
                goOn()
            }
        } onCancel: {
            Task { @MainActor in self.giveUp(id) }
        }
    }

    private func goOn() {
        while running.count < PictureQueue.width {
            let mayClip = isCalm && !running.values.contains(.clip)
            let free = waiting.filter { running[$0.name] == nil && ($0.rank != .clip || mayClip) }
            guard let next = free.min(by: { $0.goes(before: $1) }) else { return }
            waiting.removeAll { $0.id == next.id }
            running[next.name] = next.rank
            next.turn.resume()
        }
    }

    /// Too late for one whose turn has come: that one sees by itself that it was cancelled.
    private func giveUp(_ id: Int) {
        guard let at = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: at).turn.resume(throwing: CancellationError())
    }
}
