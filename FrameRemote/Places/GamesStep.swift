import CoreGraphics
import Foundation

/// What stands at a game: a button, or what has become of it.
enum GamesStep: Equatable {
    /// The frame cannot play this one.
    case nothing
    case play(String)
    case asking, hangs
}

/// All that a game's button and words come from, at one moment.
struct GamesNow {
    var link = LinkState.fresh
    /// The frame's screen is off.
    var isOff = false
    var current: FrameState.Current? = nil
    var stateAt: Date? = nil
    var going: Going? = nil
    /// Which cartridge plays, as the frame has said it last, and when that was.
    var arcade: ArcadeNow? = nil
    var arcadeAt: Date? = nil
    /// The cartridge that was picked here last.
    var picked: Cartridge? = nil

    // MARK: A drawn game

    func step(of piece: Piece) -> GamesStep {
        if going?.key == piece.key, isUnderWay { return .asking }
        if link == .fresh, !isOff, current?.key == piece.key { return .hangs }
        return play
    }

    // MARK: A cartridge

    func step(of cartridge: Cartridge) -> GamesStep {
        if isPicking, isPicked(cartridge) { return .asking }
        if hangs(cartridge) { return .hangs }
        // Another phone has picked it, or this one before the page was closed.
        if !isPicking, isComing, let id = cartridge.cartridgeID, arcade?.asked?.id == id { return .asking }
        return cartridge.cartridgeID == nil || cartridge.play == nil ? .nothing : play
    }

    /// Below its name. After a pick that led nowhere: why.
    func words(for cartridge: Cartridge) -> String? {
        guard !isPicking, isPicked(cartridge), let asked = arcade?.asked, asked.state == "failed",
              asked.id == cartridge.cartridgeID else { return GamesWords.about(cartridge) }
        return asked.msg.flatMap { $0.isEmpty ? nil : $0 } ?? "It could not be shown."
    }

    /// The one that was picked here is on its way.
    var isPicking: Bool { picked != nil && going?.key == nil && going?.title == picked?.title && isUnderWay }

    /// One is on its way, wherever it was picked.
    var isComing: Bool { link == .fresh && ["asked", "starting"].contains(arcade?.asked?.state) }

    /// The one piece whose cartridges these are.
    var isCabinet: Bool { link == .fresh && current?.caps?.contains("cartridges") == true }

    private var isUnderWay: Bool {
        switch going?.step {
        case nil, .failed?: return false
        default: return true
        }
    }

    private var play: GamesStep { .play(PieceStep.title(isGame: true, isOff: isOff)) }

    /// Its id is another one after each start of the frame.
    private func isPicked(_ cartridge: Cartridge) -> Bool { picked?.title == cartridge.title && picked?.system == cartridge.system }

    private func hangs(_ cartridge: Cartridge) -> Bool {
        guard link == .fresh, !isOff, let id = cartridge.cartridgeID, arcade?.playing == id else { return false }
        // The state may be the newer of the two, and the wall has gone on.
        if let stateAt, let arcadeAt, stateAt > arcadeAt { return isCabinet }
        return true
    }
}

enum GamesWords {
    /// What the frame does with a cartridge. nil: a word that this app does not know.
    static func about(_ cartridge: Cartridge) -> String? {
        switch cartridge.state {
        case "plays": return cartridge.how == "demo" ? "Plays its own demo" : "Plays itself"
        case "rests": return "Resting"
        case "unprobed": return "Not tried yet"
        case "nodemo": return "Shows only its title screen"
        case "fault": return "Left out after a fault"
        case "nocore": return "This frame can't run it"
        case "off": return "Kept out"
        default: return nil
        }
    }
}

/// The cartridges of one system, in the frame's order.
struct GamesShelf: Equatable {
    /// Empty: the frame has no name for it.
    var name: String
    var cartridges: [Cartridge]

    static func shelves(_ cartridges: [Cartridge]) -> [GamesShelf] {
        var shelves: [GamesShelf] = []
        for cartridge in cartridges {
            let name = cartridge.systemName ?? cartridge.system ?? ""
            if let index = shelves.firstIndex(where: { $0.name == name }) {
                shelves[index].cartridges.append(cartridge)
            } else {
                shelves.append(GamesShelf(name: name, cartridges: [cartridge]))
            }
        }
        return shelves
    }
}

/// How the drawn games stand beside each other.
enum GamesGrid {
    static let gap: CGFloat = 10

    /// Three, large. Two where a third would be narrower than 100; more where a picture would fill a tablet's height.
    static func columns(in width: CGFloat) -> Int {
        if (width - 2 * gap) / 3 < 100 { return 2 }
        return max(3, Int((width + gap) / (230 + gap)))
    }
}
