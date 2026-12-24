import XCTest
@testable import FrameRemote

final class ConnectionWordsTests: XCTestCase {
    private let home = FrameAddress(host: "eo2.local"), away = FrameAddress(host: "10.0.0.7", port: 8081)

    private func answers(_ link: LinkState, _ current: FrameAddress?, _ roundTrip: Duration? = .milliseconds(320)) -> [String] {
        ConnectionWords.ways(FrameRecord(name: "Hall", home: home, away: away), link, current, roundTrip).map { $0.answer }
    }

    func testTheOneThatAnswers() {
        let time = 0.3.formatted(.number.precision(.fractionLength(1)))
        XCTAssertEqual(answers(.fresh, home), ["Answers in \(time) s", "Not in use"])
        XCTAssertEqual(answers(.fresh, away), ["Not in use", "Answers in \(time) s"])
        XCTAssertEqual(answers(.starting(phase: nil), home, nil), ["Answers", "Not in use"])
        XCTAssertEqual(answers(.pinNeeded, home), ["Answers in \(time) s", "Not in use"], "It answers, also without the PIN")
    }

    /// The last address and its time are still there, and say nothing any more.
    func testNobodyAnswers() {
        XCTAssertEqual(answers(.silent(since: Date()), home), ["No answer", "No answer"])
        XCTAssertEqual(answers(.networkRefused, home), ["Local Network is off", "Local Network is off"])
        XCTAssertEqual(answers(.unknownName, home), ["Address not accepted", "Address not accepted"])
        XCTAssertEqual(answers(.asking, home), ["Asking…", "Asking…"])
    }

    func testTheAddresses() {
        let both = ConnectionWords.ways(FrameRecord(name: "Hall", home: home, away: away), .fresh, home, nil)
        XCTAssertEqual(both.map { $0.title }, ["At home", "Away"])
        XCTAssertEqual(both.map { $0.address }, ["eo2.local", "10.0.0.7:8081"])
        XCTAssertEqual(ConnectionWords.ways(FrameRecord(name: "Hall", home: home), .fresh, home, nil).count, 1)
        XCTAssertEqual(ConnectionWords.ways(FrameRecord(name: "Hall", home: home, away: home), .fresh, home, nil).count, 1)
    }

    func testHowLongItTook() {
        func number(_ seconds: Double, _ places: Int) -> String { seconds.formatted(.number.precision(.fractionLength(places))) }
        XCTAssertEqual(ConnectionWords.time(.milliseconds(4)), "\(number(0.1, 1)) s")
        XCTAssertEqual(ConnectionWords.time(.milliseconds(1240)), "\(number(1.2, 1)) s")
        XCTAssertEqual(ConnectionWords.time(.seconds(14)), "14 s")
    }

    func testTheVersion() {
        XCTAssertTrue(ConnectionWords.version(["CFBundleShortVersionString": "0.1.0"]).hasSuffix("0.1.0"))
        XCTAssertEqual(ConnectionWords.version(nil), Words.app)
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString"), "The app itself has one")
    }
}
