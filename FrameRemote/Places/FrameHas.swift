import CoreGraphics
import Foundation

/// What can be set on this frame, as its own state says. nil: it has no such thing, or has not said.
struct FrameHas: Equatable {
    var isScreenOn: Bool?
    /// In percent.
    var brightness: Int?
    var isAutomatic: Bool?

    init(_ state: FrameState?) {
        // While it starts it says something harmless of everything.
        guard let state, state.app?.starting != true else { return }
        isScreenOn = state.media?.screenOn
        if state.capabilities?.brightnessButton == true, let level = state.ambient?.panelBrightness, level >= 0 {
            brightness = FrameLevel.within(level)
        }
        if state.capabilities?.lightSensor == true { isAutomatic = state.ambient?.settings?.autoBrightness }
    }
}

/// The brightness in percent, and its place on the track.
enum FrameLevel {
    static let knob = CGSize(width: 40, height: 28)

    static func within(_ level: Int) -> Int { min(100, max(1, level)) }

    /// The middle of the knob, which never leaves the track.
    static func place(_ level: Int, in width: CGFloat) -> CGFloat {
        knob.width / 2 + CGFloat(within(level) - 1) / 99 * max(0, width - knob.width)
    }

    static func at(_ x: CGFloat, in width: CGFloat) -> Int {
        guard width > knob.width else { return 1 }
        return within(1 + Int(((x - knob.width / 2) / (width - knob.width) * 99).rounded()))
    }

    /// The next full ten.
    static func next(_ level: Int, isUp: Bool) -> Int {
        within(isUp ? (level / 10 + 1) * 10 : (level + 9) / 10 * 10 - 10)
    }
}

/// Why something was not sent, in the words in which the store says it of everything that it sends itself.
enum FrameTrouble {
    static func text(_ name: String, _ error: FrameError) -> String {
        let lost = "“\(name)” wasn't sent. "
        switch error {
        case .refused(_, let message): return message.isEmpty ? "The frame did not do it." : message
        case .busy: return lost + "The frame is busy."
        case .starting: return lost + "The frame is starting."
        case .pinNeeded: return lost + "This frame has a PIN."
        case .networkRefused: return lost + "Allow Local Network in Settings, so the app can find your frame."
        case .unknownName: return lost + "Your frame does not accept this address yet. Open the app once at home, then it works."
        case .noAnswer, .notAFrame, .unreadable: return lost + "Can't reach the frame."
        }
    }

    static func canTryAgain(_ error: FrameError) -> Bool {
        switch error {
        case .refused, .pinNeeded, .networkRefused, .unknownName: return false
        case .busy, .starting, .noAnswer, .notAFrame, .unreadable: return true
        }
    }

    /// nil: the frame answers, or is just being asked.
    static func of(_ link: LinkState) -> FrameError? {
        switch link {
        case .asking, .fresh, .starting: return nil
        case .silent: return .noAnswer
        case .pinNeeded: return .pinNeeded
        case .networkRefused: return .networkRefused
        case .unknownName: return .unknownName
        }
    }
}
