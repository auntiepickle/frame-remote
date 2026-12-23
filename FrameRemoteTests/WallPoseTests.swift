import XCTest
@testable import FrameRemote

final class WallPoseTests: XCTestCase {
    private func pose(_ width: CGFloat, _ height: CGFloat, _ folds: [Fold] = [], large: Bool = false, column: Bool = false) -> WallPose {
        WallPose.at(CGRect(x: 20, y: 50, width: width, height: height), folds: folds, isLargeText: large, hasColumn: column)
    }

    /// The free parts of the windows that the app is made for, with bars as high as they were guessed to be, and what comes out.
    func testTheSizesOfTheDevices() {
        let all: [(name: String, area: (CGFloat, CGFloat), column: Bool, picture: (Int, Int), words: Int, isBeside: Bool)] = [
            ("320 x 568", (280, 447), false, (150, 267), 280, false),
            ("375 x 667", (335, 546), false, (206, 366), 335, false),
            ("393 x 852", (353, 658), false, (269, 478), 353, false),
            ("852 x 393", (694, 305), false, (172, 305), 460, true),
            ("466 x 678", (342, 629), true, (267, 474), 342, false),
            ("678 x 466", (554, 416), true, (234, 416), 296, true),
            ("669 x 951", (629, 745), false, (419, 745), 186, true),
            ("744 x 1133", (704, 1023), false, (474, 843), 460, false),
            ("834 x 1210", (794, 1100), false, (518, 920), 460, false),
            ("1210 x 834", (1170, 732), false, (412, 732), 460, true),
            ("1376 x 1032", (1336, 930), false, (523, 930), 460, true),
            ("400 x 834", (360, 669), false, (275, 489), 360, false)
        ]
        for one in all {
            let made = pose(one.area.0, one.area.1, column: one.column)
            XCTAssertEqual(made.picture.width, CGFloat(one.picture.0), accuracy: 1, one.name)
            XCTAssertEqual(made.picture.height, CGFloat(one.picture.1), accuracy: 1, one.name)
            XCTAssertEqual(made.words.width, CGFloat(one.words), accuracy: 1, one.name)
            XCTAssertEqual(made.isBeside, one.isBeside, one.name)
        }
    }

    func testInAnyWindowBothLieInsideAndApart() {
        for width in stride(from: CGFloat(280), through: 1400, by: 37) {
            for height in stride(from: CGFloat(280), through: 1300, by: 41) {
                for (large, column) in [(false, false), (true, false), (false, true)] {
                    let made = pose(width, height, large: large, column: column)
                    let area = CGRect(x: 20, y: 50, width: width, height: height).insetBy(dx: -0.01, dy: -0.01)
                    let what = "\(width) x \(height), \(large), \(column)"
                    XCTAssertTrue(area.contains(made.picture), what)
                    XCTAssertTrue(area.contains(made.words), what)
                    XCTAssertEqual(made.picture.height, made.picture.width * 16 / 9, accuracy: 0.01, what)
                    XCTAssertGreaterThanOrEqual(made.picture.width, 139.99, what)
                    XCTAssertLessThan(made.picture.intersection(made.words).insetBy(dx: 0.01, dy: 0.01).height, 0.01, what)
                    XCTAssertLessThanOrEqual(made.words.width, 460, what)
                }
            }
        }
    }

    func testLargeLettersKeepRoomForTheWords() {
        XCTAssertGreaterThanOrEqual(pose(627, 287, large: true).words.height, 280, "An iPhone on its side")
        XCTAssertEqual(pose(280, 447, large: true).picture.width, 160)
    }

    func testAcrossAnUprightFold() {
        for isActive in [true, false] {
            let fold = Fold(frame: CGRect(x: 455, y: 0, width: 41, height: 669), isActive: isActive)
            let made = pose(827, 629, [fold], column: true)
            XCTAssertLessThanOrEqual(made.picture.maxX, 455)
            XCTAssertEqual(made.words.minX, 496)
            XCTAssertEqual(made.picture.height, 629, accuracy: 0.01)
            XCTAssertTrue(made.wordsHoldRows)
        }
    }

    func testLikeALaptopNothingLiesOnTheFold() {
        let place = CGRect(x: 0, y: 455, width: 669, height: 41)
        XCTAssertNil(pose(629, 800, [Fold(frame: place, isActive: false)]).lowerHalf)
        let made = pose(629, 800, [Fold(frame: place, isActive: true)])
        XCTAssertLessThanOrEqual(made.picture.maxY, 455.01)
        XCTAssertLessThanOrEqual(made.words.maxY, 455.01)
        XCTAssertTrue(made.isBeside)
        XCTAssertFalse(made.wordsHoldRows)
        XCTAssertEqual(made.lowerHalf, CGRect(x: 20, y: 496, width: 629, height: 354))
    }

    func testColumns() {
        let all: [(width: CGFloat, tiles: Int, cards: Int)] = [(280, 2, 2), (353, 3, 2), (694, 5, 4), (342, 3, 2), (554, 4, 3),
                                                               (415, 3, 2), (629, 4, 3), (704, 5, 4), (377, 3, 2), (560, 4, 3)]
        for one in all {
            XCTAssertEqual(Columns.tiles(in: one.width, isLargeText: false), one.tiles, "\(one.width)")
            XCTAssertEqual(Columns.cards(in: one.width, isLargeText: false), one.cards, "\(one.width)")
        }
        XCTAssertEqual(Columns.tiles(in: 200, isLargeText: true), 2)
        XCTAssertEqual(Columns.cards(in: 353, isLargeText: true), 1)
    }
}
