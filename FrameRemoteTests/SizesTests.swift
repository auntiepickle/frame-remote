import XCTest
@testable import FrameRemote

final class SizesTests: XCTestCase {
    func testAWindowIsMeasuredInWholePoints() {
        let one = Window(size: CGSize(width: 950.7, height: 669.2), folds: [Fold(frame: CGRect(x: 455.2, y: 0, width: 40.5, height: 669),
                                                                             isActive: true)])
        XCTAssertEqual(one.rounded.size, CGSize(width: 951, height: 669))
        XCTAssertEqual(one.rounded.folds.first?.frame, CGRect(x: 455, y: 0, width: 41, height: 669))
        XCTAssertEqual(one.rounded.rounded, one.rounded)
    }

    func testColumns() {
        for (width, columns) in [(320, 2), (393, 2), (402, 2), (600, 3), (669, 3), (1000, 4)] {
            XCTAssertEqual(Columns.tiles(in: CGFloat(width)), columns, "\(width)")
        }
    }
}
