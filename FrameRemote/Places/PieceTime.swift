import Foundation

/// How long a piece stays on the wall: in words, and what can be chosen.
enum PieceTime {
    struct Choice: Identifiable, Equatable {
        var title: String
        /// Empty: as the gallery.
        var hold: Hold
        var id: String { title }
    }

    // MARK: One piece

    static func choices(isGame: Bool) -> [Choice] {
        let holds: [Hold] = isGame ? [1, 3, 5].map { Hold(games: $0) } : [5, 15, 60].map { Hold(seconds: $0 * 60) }
        return [Choice(title: "As the gallery", hold: Hold())] + holds.map { Choice(title: text($0) ?? "", hold: $0) }
    }

    /// What was set for this piece alone. nil: nothing.
    static func own(_ piece: Piece?, _ current: FrameState.Current?) -> Hold? {
        // The list may be older than the state.
        let isBrought = current?.holdSource.map { $0 == "scene" } ?? isDrawn(piece)
        let hold = piece?.hold ?? (isBrought ? nil : current?.hold)
        return hold == Hold() ? nil : hold
    }

    /// What holds now. nil: the app cannot know it, or the chosen field says it already.
    /// `current`: only if this is the piece that hangs.
    static func now(_ key: PieceKey, _ piece: Piece?, _ current: FrameState.Current?, _ wall: CollectionWall) -> String? {
        if let set = own(piece, current) {
            let isGame = piece?.isGame == true || current?.isGame == true
            return choices(isGame: isGame).contains { $0.hold == set } ? nil : text(set)
        }
        if isDrawn(piece) {
            // It can bring a time along that goes before the gallery's, and the frame tells that only of the one that hangs.
            guard let current else { return nil }
            if let usual = current.hold.flatMap({ text($0) }) { return "Usually \(usual)" }
        }
        return minutes(key, isHanging: current != nil, wall).flatMap { text(minutes: $0) }.map { "\($0), as the gallery" }
    }

    private static func isDrawn(_ piece: Piece?) -> Bool { piece?.type == "scene" }

    /// The gallery's time, if there is only one that it can be.
    private static func minutes(_ key: PieceKey, isHanging: Bool, _ wall: CollectionWall) -> Double? {
        let galleries = wall.galleries(with: key)
        if isHanging || wall.hanging?.isEmpty == true || galleries.contains(where: { wall.hangs($0) }) { return wall.minutesEach }
        let times = Set(galleries.map { $0.intervalMinutes ?? 0 })
        guard times.count == 1, let time = times.first else { return nil }
        if time > 0 { return time }
        // The wall's own time, which the frame tells only while no gallery has set another one.
        return wall.timeSetter == nil ? wall.minutesEach : nil
    }

    // MARK: The wall

    /// In minutes, with the one that holds now, if that is another.
    static func intervals(now: Int?) -> [Int] {
        let usual = [5, 10, 15, 30, 60, 180]
        guard let now, now > 0, !usual.contains(now) else { return usual }
        return (usual + [now]).sorted()
    }

    // MARK: Words

    static func text(_ hold: Hold) -> String? {
        if let loops = hold.loops, loops > 0 { return loops == 1 ? "1 loop" : "\(loops) loops" }
        if let games = hold.games, games > 0 { return games == 1 ? "1 game" : "\(games) games" }
        if let seconds = hold.seconds, seconds > 0 { return text(seconds: seconds) }
        return nil
    }

    static func text(minutes: Double) -> String? {
        // A year, and more than any frame takes.
        guard minutes > 0, minutes < 525_600 else { return nil }
        return text(seconds: max(1, Int((minutes * 60).rounded())))
    }

    private static func text(seconds: Int) -> String {
        if seconds < 120, seconds != 60 { return "\(seconds) sec" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        if rest > 0 { return "\(hours) h \(rest) min" }
        return hours == 1 ? "1 hour" : "\(hours) hours"
    }
}
