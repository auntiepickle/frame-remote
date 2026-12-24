import Foundation

/// The digits as they are typed, and what became of them. Nothing here says which they are, and nothing writes them down.
struct PinEntry: Equatable {
    /// What is being tried. The count makes the same digits once more another try: a task goes by it.
    struct Try: Equatable {
        var digits: String
        var count: Int
    }

    static let least = 4, most = 12

    private(set) var digits = ""
    private(set) var asked: Try?
    private(set) var trouble: FrameError?
    /// What was pasted is no PIN.
    private(set) var isOdd = false
    /// How often the frame has said no.
    private(set) var misses = 0
    private var count = 0

    var isEnough: Bool { digits.count >= PinEntry.least }

    /// Whoever types on has seen a mistake: what was sent before does not matter any more.
    mutating func press(_ digit: Character) {
        guard digit.isASCII, digit.isNumber, digits.count < PinEntry.most else { return }
        digits.append(digit)
        change()
    }

    mutating func delete() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
        change()
    }

    mutating func paste(_ text: String) {
        let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
        change()
        if (PinEntry.least...PinEntry.most).contains(new.count), new.allSatisfy({ $0.isASCII && $0.isNumber }) {
            digits = new
        } else {
            isOdd = true
        }
    }

    mutating func unlock() {
        guard isEnough else { return }
        isOdd = false
        count += 1
        trouble = nil
        asked = Try(digits: digits, count: count)
    }

    /// Only a wrong PIN has to be typed again. Without an answer nobody knows whether it was right.
    mutating func failed(_ error: FrameError) {
        guard asked != nil else { return }
        asked = nil
        trouble = error
        guard error == .pinNeeded else { return }
        digits = ""
        misses += 1
    }

    private mutating func change() {
        asked = nil
        trouble = nil
        isOdd = false
    }
}
