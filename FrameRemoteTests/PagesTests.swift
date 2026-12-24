import XCTest
@testable import FrameRemote

final class PagesTests: XCTestCase {
    private func pages(_ width: CGFloat, _ height: CGFloat, _ folds: Fold..., large: Bool = false) -> Pages {
        Pages.at(Window(size: CGSize(width: width, height: height), folds: folds), isLargeText: large)
    }

    func testByTheWindow() {
        for (width, height) in [(320, 568), (375, 667), (393, 852), (852, 393), (956, 440), (466, 678), (678, 466), (475, 669),
                                (744, 1133), (600, 834), (819, 900), (820, 599)] {
            XCTAssertEqual(pages(CGFloat(width), CGFloat(height)), .one, "\(width) x \(height)")
        }
        XCTAssertEqual(pages(820, 600), .beside(410, 410))
        XCTAssertEqual(pages(834, 1210), .beside(417, 417))
        XCTAssertEqual(pages(1210, 834), .beside(600, 600))
        XCTAssertEqual(pages(1376, 1032), .beside(600, 600))
    }

    func testAWindowIsMeasuredInWholePoints() {
        let one = Window(size: CGSize(width: 950.7, height: 669.2), folds: [Fold(frame: CGRect(x: 455.2, y: 0, width: 40.5, height: 669),
                                                                             isActive: true)])
        XCTAssertEqual(one.rounded.size, CGSize(width: 951, height: 669))
        XCTAssertEqual(one.rounded.folds.first?.frame, CGRect(x: 455, y: 0, width: 41, height: 669))
        XCTAssertEqual(one.rounded.rounded, one.rounded)
    }

    func testLargeLettersNeedMore() {
        XCTAssertEqual(pages(999, 800, large: true), .one)
        XCTAssertEqual(pages(1000, 800, large: true), .beside(500, 500))
    }

    func testAnUprightFoldIsTheBorderAlsoWhileThePhoneLiesFlat() {
        let place = CGRect(x: 455, y: 0, width: 41, height: 669)
        for isActive in [true, false] {
            XCTAssertEqual(pages(951, 669, Fold(frame: place, isActive: isActive)), .beside(455, 496))
        }
        XCTAssertEqual(pages(951, 669, Fold(frame: place, isActive: true), large: true), .beside(455, 496))
        // At the edge of a window that takes one half of the screen.
        XCTAssertEqual(pages(475, 669, Fold(frame: CGRect(x: 455, y: 0, width: 20, height: 669), isActive: true)), .one)
    }

    func testALyingFoldCountsOnlyWhenItIsBent() {
        let place = CGRect(x: 0, y: 455, width: 669, height: 41)
        XCTAssertEqual(pages(669, 951, Fold(frame: place, isActive: false)), .one)
        XCTAssertEqual(pages(669, 951, Fold(frame: place, isActive: true)), .stacked(455, 496))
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
