import XCTest
@testable import FrameRemote

/// The rules here are the ones that the frame's own configuration and its website write.
final class NightHoursTests: XCTestCase {
    private func night(_ from: Int, _ to: Int, _ nights: NightHours.Nights = .all) -> NightHours {
        NightHours(from: from, to: to, nights: nights)
    }

    // MARK: Read

    func testTheFramesOwnExamples() {
        XCTAssertEqual(NightHours.read([]), .off)
        XCTAssertEqual(NightHours.read(["* 23 * * *", "* 0-6 * * *"]), .on(.usual))
        XCTAssertEqual(NightHours.read(["* 1-6 * * *"]), .on(night(60, 420)))
        XCTAssertEqual(NightHours.read(["* 1-4 * * *"]), .on(night(60, 300)))
    }

    /// In another order, in pieces, and with more space than is needed.
    func testTheSameNightInOtherWords() {
        XCTAssertEqual(NightHours.read(["  * 0-2 * * *", "* 3,4,5,6 * * * ", "0-29 23  * * *", "30-59 23 * * *"]), .on(.usual))
        XCTAssertEqual(NightHours.read(["*/1 23,0-6 * * 0-6"]), .on(.usual))
    }

    func testWhichNights() {
        XCTAssertEqual(NightHours.read(["* 23 * * 0-4", "* 0-6 * * 1-5"]), .on(night(1380, 420, .sundayToThursday)))
        XCTAssertEqual(NightHours.read(["* 23 * * 5,6", "* 0-6 * * 0,6"]), .on(night(1380, 420, .fridayAndSaturday)),
                       "Saturday's night ends on Sunday, at the week's beginning")
        XCTAssertEqual(NightHours.read(["* 1-5 * * 5,6"]), .on(night(60, 360, .fridayAndSaturday)))
    }

    func testWhatIsLeftAlone() {
        let others: [[String]] = [
            ["23:00-07:00"], ["* 23 * *"], ["* 23 * * *", ""],             // no rules of the frame
            ["* x * * *"], ["* -5 * * *"], ["* 1-b * * *"], ["*/x 1 * * *"],
            ["* 23 1 * *"], ["* 23 * 12 *"],                                // a day of the month, a month
            ["* 23 * * 1"], ["* 23 * * 1-5"],                               // other nights
            ["* 23 * * *", "* 0-6 * * *", "* 13 * * *"],                    // a nap
            ["* 23 * * *", "* 0-6 * * 1-5", "* 0-8 * * 0,6"],               // longer at the weekend
            ["* * * * *"], ["* 24 * * *"], ["* 5 * * 7"],                   // always, never, and 7 is no day on the frame
            ["*/2 23 * * *"], ["* 12-23 * * 5", "* * * * 6", "* 0-11 * * 0"]
        ]
        for rules in others { XCTAssertEqual(NightHours.read(rules), .byHand, "\(rules)") }
    }

    // MARK: Written

    func testTheWebsitesLines() {
        XCTAssertEqual(NightHours.usual.rules, ["* 23 * * *", "* 0-6 * * *"])
        XCTAssertEqual(night(1380, 0).rules, ["* 23 * * *"])
        XCTAssertEqual(night(1350, 390).rules, ["30-59 22 * * *", "* 23 * * *", "* 0-5 * * *", "0-29 6 * * *"])
        XCTAssertEqual(night(1350, 390, .sundayToThursday).rules,
                       ["30-59 22 * * 0-4", "* 23 * * 0-4", "* 0-5 * * 1-5", "0-29 6 * * 1-5"])
        XCTAssertEqual(night(1380, 60, .fridayAndSaturday).rules, ["* 23 * * 5,6", "* 0 * * 0,6"])
        XCTAssertEqual(night(75, 105).rules, ["15-44 1 * * *"])
        XCTAssertEqual(night(1439, 1).rules, ["59-59 23 * * *", "0-0 0 * * *"])
        XCTAssertEqual(night(90, 150).rules, ["30-59 1 * * *", "0-29 2 * * *"])
        XCTAssertEqual(night(600, 600).rules, [])
    }

    func testThereAndBack() {
        for nights in NightHours.Nights.allCases {
            for from in stride(from: 0, to: 1440, by: 101) {
                for to in stride(from: 5, to: 1440, by: 170) where from != to {
                    let hours = night(from, to, nights)
                    XCTAssertEqual(NightHours.read(hours.rules), .on(hours))
                }
            }
        }
        for hours in [night(0, 1439), night(1439, 0), night(1, 0), night(1439, 1438)] {
            XCTAssertEqual(NightHours.read(hours.rules), .on(hours))
        }
    }
}
