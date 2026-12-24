import Foundation

/// The first thing in a piece's panel: one line, or one key.
enum PieceStep: Equatable {
    /// It is on its way, or the frame is silent about what hangs: the panel says that by itself.
    case nothing
    case hangs(until: String)
    /// It lies in Storage, and there is nothing else to be done with it.
    case putBack
    case hang(String)

    /// `isOff`: the frame's screen is off.
    static func of(_ key: PieceKey, _ known: Piece?, _ now: WallNow, isOff: Bool) -> PieceStep {
        if let going = now.going, going.key == key {
            // For the moment in which that is said, it can be tried again.
            guard case .failed = going.step else { return .nothing }
        }
        if let current = now.state?.media?.current, current.key == key {
            guard now.link == .fresh else { return .nothing }
            return .hangs(until: until(now, isOff: isOff))
        }
        if known?.hidden == true { return .putBack }
        return .hang(title(isGame: known?.isGame == true, isOff: isOff))
    }

    /// Nothing turns the screen on without saying so.
    static func title(isGame: Bool, isOff: Bool) -> String {
        if isGame { return isOff ? "Turn on and play" : Words.play }
        return isOff ? "Turn on and hang" : Words.hangNow
    }

    /// Goes on after "On the wall".
    private static func until(_ now: WallNow, isOff: Bool) -> String {
        if isOff { return "the screen is off" }
        if now.state?.pixel?.active == true { return "behind a note" }
        if WallWords.isCovered(now.state) { return "behind the music" }
        let text = WallWords.small(now)
        return text.prefix(1).lowercased() + text.dropFirst()
    }
}
