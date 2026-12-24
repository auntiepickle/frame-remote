import XCTest
@testable import FrameRemote

final class PieceChipsTests: XCTestCase {
    private func places(_ widths: [CGFloat], in width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        PieceChips.places(widths.map { CGSize(width: $0, height: 44) }, in: width, gap: 6)
    }

    func testOneRow() {
        let one = places([100, 80], in: 186)
        XCTAssertEqual(one.points, [CGPoint(x: 0, y: 0), CGPoint(x: 106, y: 0)])
        XCTAssertEqual(one.size, CGSize(width: 186, height: 44))
        XCTAssertEqual(places([100, 80], in: .infinity).size, CGSize(width: 186, height: 44))
    }

    func testTheNextRow() {
        let two = places([100, 81, 20], in: 186)
        XCTAssertEqual(two.points, [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 50), CGPoint(x: 87, y: 50)])
        XCTAssertEqual(two.size, CGSize(width: 107, height: 94))
    }

    func testOneThatIsTooWideStandsAlone() {
        let wide = places([300, 50], in: 186)
        XCTAssertEqual(wide.points, [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 50)], "No empty row above it")
        XCTAssertEqual(wide.size.height, 94)
    }

    func testNone() {
        XCTAssertEqual(places([], in: 186).size, .zero)
    }
}
