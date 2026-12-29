import XCTest
@testable import FrameRemote

final class ConnectionWordsTests: XCTestCase {
    private let home = FrameAddress(host: "eo2.local"), away = FrameAddress(host: "10.0.0.7", port: 8081)

    private func answers(_ link: LinkState, _ current: FrameAddress?, _ roundTrip: Duration? = .milliseconds(320)) -> [String] {
        ConnectionWords.ways(FrameRecord(name: "Hall", home: home, away: away), link, current, roundTrip).map { $0.answer }
    }

    func testTheOneThatAnswers() {
        XCTAssertEqual(answers(.fresh, home), ["Answers", "Not in use"])
        XCTAssertEqual(answers(.fresh, away), ["Not in use", "Answers"])
        let time = 1.2.formatted(.number.precision(.fractionLength(1)))
        XCTAssertEqual(answers(.fresh, home, .milliseconds(1240)), ["Answers in \(time) sec", "Not in use"], "Only a slow one is timed")
        XCTAssertEqual(answers(.starting(phase: nil), home, nil), ["Answers", "Not in use"])
        XCTAssertEqual(answers(.pinNeeded, home), ["Answers", "Not in use"], "It answers, also without the PIN")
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

    /// The number that it has at home is no other way: it stands there while it is in use.
    func testTheNumberAtHome() {
        let number = FrameAddress(host: "10.0.0.5"), record = FrameRecord(name: "Hall", home: home, away: away, number: number)
        let ways = ConnectionWords.ways(record, .fresh, number, nil)
        XCTAssertEqual(ways.map { $0.address }, ["10.0.0.5", "10.0.0.7:8081"])
        XCTAssertEqual(ways.map { $0.answer }, ["Answers", "Not in use"])
        XCTAssertEqual(ConnectionWords.ways(record, .fresh, away, nil).map { $0.address }, ["eo2.local", "10.0.0.7:8081"])
    }

    func testTheWebsite() {
        let record = FrameRecord(name: "Hall", home: home, away: away)
        XCTAssertEqual(ConnectionWords.website(record, away).absoluteString, "http://10.0.0.7:8081/app", "The address in use")
        XCTAssertEqual(ConnectionWords.website(record, nil).absoluteString, "http://eo2.local:8080/app")
    }

    func testHowLongItTook() {
        func number(_ seconds: Double, _ places: Int) -> String { seconds.formatted(.number.precision(.fractionLength(places))) }
        XCTAssertEqual(ConnectionWords.time(.milliseconds(4)), "\(number(0.1, 1)) sec")
        XCTAssertEqual(ConnectionWords.time(.milliseconds(1240)), "\(number(1.2, 1)) sec")
        XCTAssertEqual(ConnectionWords.time(.seconds(14)), "14 sec")
    }

    func testTheVersion() {
        XCTAssertTrue(ConnectionWords.version(["CFBundleShortVersionString": "0.1.0"]).hasSuffix("0.1.0"))
        XCTAssertEqual(ConnectionWords.version(nil), Words.app)
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString"), "The app itself has one")
    }
}
