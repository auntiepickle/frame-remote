/// Why the frame did not do it, as far as a screen has to tell the cases apart.
enum FrameError: Error, Equatable, Sendable {
    /// Timed out, unreachable, or the connection was lost twice.
    case noAnswer
    /// iOS: the app may not use the local network.
    case networkRefused
    case starting(phase: String?)
    /// 503 to the end.
    case busy
    /// 401
    case pinNeeded
    /// 421: the frame does not know itself by the name or number it was asked under.
    case unknownName
    case notAFrame
    /// The frame said no. The message is empty when it gave none, as `/control` never does.
    case refused(status: Int, message: String)
    case unreadable
}
