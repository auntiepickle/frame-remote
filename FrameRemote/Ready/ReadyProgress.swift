/// How much of the waiting step is done, in bytes. What nobody knows yet is guessed, and the guess gives way to what the frame says. So the
/// share could go back, and what is shown does not: it waits until the truth has caught up.
struct ReadyProgress: Equatable {
    struct Part: Equatable {
        var expected: Double
        var done = 0.0
        /// Whatever it was, there is no more of it to come.
        mutating func end() { expected = done }
    }

    /// As the frame has them when it holds a thousand pieces.
    var lists = Part(expected: 100_000)
    var soft = Part(expected: 500_000)
    var sharp = Part(expected: Double(ReadyProgress.sharpBytes))
    /// Between 0 and 1, and never less than before.
    private(set) var shown = 0.0

    /// So much of the sharp ones is worth waiting for. On a slow link that is ten seconds.
    static let sharpBytes = 150_000
    static let tileBytes = 6500.0
    /// Of one piece in the pack.
    static let softBytes = 410.0
    /// The small one of an older frame.
    static let smallBytes = 3000.0

    /// The true share, as far as it is known.
    var share: Double {
        let all = [lists, soft, sharp], expected = all.reduce(0) { $0 + max($1.expected, $1.done) }
        guard expected > 0 else { return 1 }
        return min(1, all.reduce(0) { $0 + $1.done } / expected)
    }

    /// After each change.
    mutating func show() {
        // Full only at the end.
        shown = max(shown, min(share, 0.99))
    }

    mutating func end() { shown = 1 }
}
