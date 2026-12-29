import CoreGraphics
import Foundation

/// What one step on the way to a frame says, and what can be pressed there.
struct FindPage: Equatable {
    enum Act: Equatable {
        case look, type, yes, settings
        /// While the pictures come.
        case open, again, pin
    }

    struct Key: Equatable {
        var title: String
        var act: Act
    }

    var title: String
    /// Three at most, each short: a whole paragraph is not read.
    var points: [String] = []
    /// One sentence in place of the points.
    var text = ""
    var isWaiting = false
    /// The one main button, and the quiet one below it. One of them is always there.
    var main: Key? = nil
    var second: Key? = nil
    /// Below the words stands how much has come.
    var hasBar = false

    /// What the words need in ordinary letters, computed and rather too much than too little.
    func height(in width: CGFloat) -> CGFloat {
        func lines(_ text: String, _ letter: CGFloat, _ width: CGFloat) -> CGFloat {
            max(1, (CGFloat(text.count) * letter / max(width, 1)).rounded(.up))
        }
        var height = lines(title, 14.8, width) * 34
        if !points.isEmpty { height += 7 }
        for point in points { height += lines(point, 8.6, width - 20) * 22 + 10 }
        if !text.isEmpty { height += 6 + lines(text, 8.6, width - (isWaiting ? 30 : 0)) * 22 }
        if hasBar { height += 24 }
        return height
    }
}

/// The steps as words. Plain functions of what they are given.
enum FindWords {
    static let typeIt = "Type its address"
    /// Two slow ones only turn the screen off and on again.
    static let twice = "Press the button on top of the frame twice, quickly."

    /// `isFirst`: no frame is in use yet. `device`: "iPhone" or "iPad".
    static func page(_ flow: FindFlow, isFirst: Bool, device: String) -> FindPage {
        let type = FindPage.Key(title: typeIt, act: .type), isAnother = flow.isAnother
        switch flow.step {
        case .begin:
            // iOS asks only once, and whoever adds another frame has answered long ago.
            let what = isAnother ? "The new frame has to be plugged in." : "The frame has to be plugged in."
            let points = isFirst ? ["Your \(device) will ask to use your home network.", "Tap Allow."]
                : [what, "This \(device) has to be on the same Wi-Fi."]
            return FindPage(title: isAnother ? "Find another frame" : "Find your frame", points: points,
                            main: FindPage.Key(title: "Find it", act: .look))
        case .looking:
            return FindPage(title: isAnother ? "Looking for another frame" : "Looking for your frame",
                            text: flow.isSlow ? "Still looking…" : "On your home Wi-Fi", isWaiting: true, second: type)
        case .found(let frame):
            return FindPage(title: "Is this your frame?", text: shown(frame), main: FindPage.Key(title: "Yes", act: .yes),
                            second: FindPage.Key(title: "No, type its address", act: .type))
        case .nowhere(let error):
            // Nothing about the known one, which may well be there.
            return isAnother ? noOther(type) : nowhere(error, device, type)
        case .refused:
            return FindPage(title: "Allow Local Network", points: ["Tap Open Settings.", "Turn on Local Network.",
                                                                    "Come back here. The search goes on by itself."],
                            main: FindPage.Key(title: "Open Settings", act: .settings), second: type)
        case .typing:
            return FindPage(title: typeIt, points: [twice, "It shows its address for 30 seconds."],
                            second: FindPage.Key(title: "Look again", act: .look))
        }
    }

    private static func noOther(_ type: FindPage.Key) -> FindPage {
        FindPage(title: "No other frame found",
                 points: ["The new one has to be plugged in.", "Just plugged in? Give it two minutes."],
                 main: FindPage.Key(title: Words.tryAgain, act: .look), second: type)
    }

    private static func nowhere(_ error: FrameError, _ device: String, _ type: FindPage.Key) -> FindPage {
        let again = FindPage.Key(title: Words.tryAgain, act: .look)
        switch error {
        case .starting, .busy:
            return FindPage(title: "Your frame is starting", points: ["Wait until a picture hangs.", "Then tap \(Words.tryAgain)."],
                            main: again, second: type)
        case .noAnswer, .networkRefused:
            return FindPage(title: "Can’t find your frame",
                            points: ["Check that the frame is plugged in.", "Check that this \(device) is on your home Wi-Fi.",
                                     "Just plugged in? Give it two minutes."],
                            main: again, second: type)
        case .pinNeeded, .unknownName, .notAFrame, .refused, .unreadable:
            // Something has the frame's usual name and is none.
            return FindPage(title: "Can’t find your frame",
                            points: ["Something else on your Wi-Fi answers in its place.", twice, "Then type the address that it shows."],
                            main: type, second: again)
        }
    }

    private static func shown(_ frame: FoundFrame) -> String {
        let who = frame.name.isEmpty ? "It" : frame.name
        switch frame.shows {
        case .piece(let title): return "\(who) shows “\(title)”"
        case .note: return "\(who) shows a note"
        case .music: return "\(who) shows the music that plays"
        case .nothing: return "\(who) has nothing on the wall yet"
        case .dark: return "\(who) is there, but its screen is off"
        case .starting: return "\(who) is just starting"
        }
    }

    /// Below the field for the address. nil: there is nothing to say.
    static func line(_ flow: FindFlow) -> String? {
        guard flow.step == .typing else { return nil }
        if flow.isAsking { return flow.isSlow ? "Still asking…" : "Asking the frame…" }
        switch flow.trouble {
        case nil: return nil
        case .noAddress?: return "That can’t be it. Type it just as the frame shows it."
        case .failed(let error)?: return failed(error)
        }
    }

    private static func failed(_ error: FrameError) -> String {
        switch error {
        case .noAnswer, .networkRefused: return "Nothing answers there. Check the address and your Wi-Fi."
        case .starting, .busy: return "The frame is starting. Try again in a minute."
        case .unknownName: return "The frame does not accept this address. Type the one that it shows."
        case .pinNeeded, .notAFrame, .refused, .unreadable: return "Something answers there, but it is not a frame."
        }
    }

    // MARK: The PIN

    static let pin = "Enter the frame’s PIN"
    static let noOne = "No one knows the PIN"
    /// Whoever lets go after 5 to 10 seconds starts the frame again, and the PIN stays: so it says when.
    static let remove = "Hold the button on top of the frame for 10 seconds, until it says “PIN removed”. That removes it for everyone."

    /// Below the digits.
    static func line(_ entry: PinEntry) -> String? {
        if entry.asked != nil { return "Asking the frame…" }
        if entry.isOdd { return "That is no PIN. It has 4 to 12 digits." }
        guard let error = entry.trouble else { return nil }
        switch error {
        case .pinNeeded: return "That PIN isn’t right. Try again."
        case .starting: return "The frame is starting. Try again in a minute."
        case .busy: return "The frame is busy. Try again."
        case .networkRefused: return "Allow Local Network in Settings, so \(Words.app) can reach your frame."
        case .unknownName: return "Your frame does not accept this address yet."
        case .refused(_, let message) where !message.isEmpty: return message
        case .noAnswer, .notAFrame, .refused, .unreadable: return "\(Words.silent). Try again."
        }
    }

    /// For VoiceOver: how many, and never which.
    static func typed(_ count: Int) -> String {
        count == 0 ? "No digits typed" : count == 1 ? "1 digit typed" : "\(count) digits typed"
    }
}
