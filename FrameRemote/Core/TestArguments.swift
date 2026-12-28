#if DEBUG
import CoreGraphics
import Foundation

/// How a test run starts the app: -testReset, -testHost <host:port>, -testAway <host:port>, -testPIN <digits>,
/// -testOpen <wall|collection|storage|hanging|games|frame|sending|note>, -testWindow <width>x<height>, -testFind <host:port> (where the
/// first page looks for a frame: nothing in a test run has the frame's name), -testReady (with -testHost: gets the pictures first, as after
/// a first connection; without it a test begins at once), -testEmpty (counts the fields of a list that begin without a picture),
/// -testStill (as with "Reduce Motion", for the clips alone: no test can turn that on).
struct TestArguments: Equatable {
    enum Open: String { case wall, collection, storage, hanging, games, frame, sending, note }

    var isReset = false
    var host: FrameAddress? = nil
    var away: FrameAddress? = nil
    var pin: String? = nil
    var open: Open? = nil
    var window: CGSize? = nil
    var find: FrameAddress? = nil
    var getsReady = false
    var countsEmpty = false
    var isStill = false

    init(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        isReset = arguments.contains("-testReset")
        getsReady = arguments.contains("-testReady")
        countsEmpty = arguments.contains("-testEmpty")
        isStill = arguments.contains("-testStill")
        host = value("-testHost").flatMap { FrameAddress(typed: $0) }
        away = value("-testAway").flatMap { FrameAddress(typed: $0) }
        find = value("-testFind").flatMap { FrameAddress(typed: $0) }
        pin = value("-testPIN")
        open = value("-testOpen").flatMap { Open(rawValue: $0) }
        let sides = (value("-testWindow") ?? "").split(separator: "x").compactMap { Double($0) }
        if sides.count == 2 { window = CGSize(width: sides[0], height: sides[1]) }
    }
}
#endif
