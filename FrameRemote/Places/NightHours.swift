import Foundation

/// The hours in which the frame's screen goes off by itself. The frame keeps them as rules, see `DarkHours`; the website writes them for
/// one time from, one time to and one of three choices of nights, and so does this, line for line the same.
struct NightHours: Equatable, Sendable {
    enum Nights: CaseIterable, Sendable {
        case all, sundayToThursday, fridayAndSaturday

        var title: String {
            switch self {
            case .all: return "Every night"
            case .sundayToThursday: return "Sunday to Thursday"
            case .fridayAndSaturday: return "Friday and Saturday"
            }
        }

        /// The days on which it goes dark. Sunday is 0.
        fileprivate var days: Set<Int> {
            switch self {
            case .all: return Set(0...6)
            case .sundayToThursday: return Set(0...4)
            case .fridayAndSaturday: return [5, 6]
            }
        }

        fileprivate var evening: String {
            switch self {
            case .all: return "*"
            case .sundayToThursday: return "0-4"
            case .fridayAndSaturday: return "5,6"
            }
        }

        /// The days after those.
        fileprivate var morning: String {
            switch self {
            case .all: return "*"
            case .sundayToThursday: return "1-5"
            case .fridayAndSaturday: return "0,6"
            }
        }
    }

    /// What a frame's rules say.
    enum Reading: Equatable, Sendable {
        case off, on(NightHours)
        /// Something else than one time from, one time to and one of the three choices, or nothing that can be read. It stays as it is.
        case byHand
    }

    /// Minutes of the day. Never the same: that would be no night, or all day.
    var from: Int
    var to: Int
    var nights = Nights.all

    /// What stands there until somebody has chosen other hours, as on the website.
    static let usual = NightHours(from: 23 * 60, to: 7 * 60)

    // MARK: Written

    var rules: [String] {
        if from < to { return NightHours.rules(from, to, nights.evening) }
        if from == to { return [] }
        return NightHours.rules(from, day, nights.evening) + NightHours.rules(0, to, nights.morning)
    }

    /// Within one day. Up to three: a part of the first hour, the whole hours, a part of the last one.
    private static func rules(_ from: Int, _ to: Int, _ days: String) -> [String] {
        guard from < to else { return [] }
        let first = from / 60, last = to / 60, start = from % 60, rest = to % 60
        if first == last { return ["\(start)-\(rest - 1) \(first) * * \(days)"] }
        var lines: [String] = []
        if start > 0 { lines.append("\(start)-59 \(first) * * \(days)") }
        let whole = start > 0 ? first + 1 : first
        if whole < last { lines.append("* \(whole == last - 1 ? "\(whole)" : "\(whole)-\(last - 1)") * * \(days)") }
        if rest > 0 { lines.append("0-\(rest - 1) \(last) * * \(days)") }
        return lines
    }

    // MARK: Read

    static func read(_ rules: [String]) -> Reading {
        if rules.isEmpty { return .off }
        var isDark = [Bool](repeating: false, count: week)
        for line in rules {
            let fields = line.split(whereSeparator: \.isWhitespace)
            // A day of the month or a month is more than can be shown here.
            guard fields.count == 5, fields[2] == "*", fields[3] == "*", let minutes = DarkHours.numbers(fields[0], 0...59),
                  let hours = DarkHours.numbers(fields[1], 0...23), let days = DarkHours.numbers(fields[4], 0...6) else { return .byHand }
            for day in days {
                for hour in hours {
                    for minute in minutes { isDark[(day * 24 + hour) * 60 + minute] = true }
                }
            }
        }

        /// The week is a ring: Saturday's night ends on Sunday.
        func length(from start: Int) -> Int {
            var length = 0
            while length < week, isDark[(start + length) % week] { length += 1 }
            return length
        }
        let starts = isDark.indices.filter { isDark[$0] && !isDark[($0 + week - 1) % week] }
        guard let first = starts.first else { return .byHand }
        let long = length(from: first)
        guard long < day, starts.allSatisfy({ $0 % day == first % day && length(from: $0) == long }) else { return .byHand }
        let days = Set(starts.map { $0 / day })
        guard let nights = Nights.allCases.first(where: { $0.days == days }) else { return .byHand }
        return .on(NightHours(from: first % day, to: (first + long) % day, nights: nights))
    }
}

private let day = 24 * 60
private let week = 7 * day
