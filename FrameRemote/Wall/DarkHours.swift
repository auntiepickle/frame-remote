import Foundation

/// When the frame's screen comes on again by itself. The frame keeps its dark hours as rules of five fields, "minute hour day month
/// weekday", such as "* 23 * * *" and "* 0-6 * * *": the screen is off in every minute that one of them names. Every field has to match,
/// and Sunday is 0. The rules count in the frame's time.
struct DarkHours {
    private let rules: [[Set<Int>]]

    /// When it ends for this frame. The phone's zone stands for one that the frame does not name.
    static func end(_ config: FrameState.Config?, from date: Date) -> Date? {
        guard let lines = config?.quietHours, !lines.isEmpty else { return nil }
        var calendar = Calendar.current
        if let zone = config?.timezone, !zone.isEmpty, let known = TimeZone(identifier: zone) { calendar.timeZone = known }
        return DarkHours(lines).end(from: date, calendar)
    }

    /// A rule that cannot be read names no minute.
    init(_ lines: [String]) {
        rules = lines.compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            let limits = [0...59, 0...23, 1...31, 1...12, 0...6]
            guard fields.count == limits.count else { return nil }
            var read: [Set<Int>] = []
            for (field, limit) in zip(fields, limits) {
                guard let numbers = DarkHours.numbers(field, limit) else { return nil }
                read.append(numbers)
            }
            return read
        }
    }

    /// The first minute that is not dark; nil if it is not dark now, or never ends within a day.
    func end(from date: Date, _ calendar: Calendar = .current) -> Date? {
        guard isDark(date, calendar),
              let start = calendar.dateInterval(of: .minute, for: date)?.start else { return nil }
        for minute in 1...(24 * 60) {
            let later = start.addingTimeInterval(Double(minute) * 60)
            if !isDark(later, calendar) { return later }
        }
        return nil
    }

    private func isDark(_ date: Date, _ calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.minute, .hour, .day, .month, .weekday], from: date)
        guard let minute = parts.minute, let hour = parts.hour, let day = parts.day, let month = parts.month,
              let weekday = parts.weekday else { return false }
        let now = [minute, hour, day, month, weekday - 1]
        return rules.contains { rule in zip(rule, now).allSatisfy { $0.contains($1) } }
    }

    /// "*", "7", "0-6", each with a "/step", and lists of them. nil: not to be read.
    private static func numbers(_ field: Substring, _ limit: ClosedRange<Int>) -> Set<Int>? {
        var all: Set<Int> = []
        for part in field.split(separator: ",", omittingEmptySubsequences: false) {
            let halves = part.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            var step = 1
            if halves.count == 2 {
                guard let number = Int(halves[1]) else { return nil }
                step = max(1, number)
            }
            if halves[0] == "*" {
                // Counted from 0, also where the days begin at 1.
                all.formUnion(limit.filter { $0 % step == 0 })
                continue
            }
            let ends = halves[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { Int($0) }
            guard let first = ends[0], let last = ends[ends.count - 1] else { return nil }
            if first <= last { all.formUnion(limit.filter { $0 >= first && $0 <= last && ($0 - first) % step == 0 }) }
        }
        return all
    }
}
