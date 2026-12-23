import XCTest
@testable import FrameRemote

final class TrailTests: XCTestCase {
    private let filter = Place.filter(.wall)

    private func trail(_ steps: Place..., list: Bool = true) -> Trail {
        var trail = Trail(beginsWithList: list)
        for step in steps { trail.open(step) }
        return trail
    }

    func testAPieceStandsBesideItsGallery() {
        let trail = self.trail(.gallery("One"), .piece("a"))
        XCTAssertEqual(trail.stack(areTwo: false), [.gallery("One"), .piece("a")])
        XCTAssertEqual(trail.stack(areTwo: true), [.gallery("One")])
        XCTAssertEqual(trail.beside(.gallery("One")), .piece("a"))
        XCTAssertNil(trail.beside(nil), "A gallery is a list of its own")
    }

    func testASettingStandsBesideTheTabsFirstPage() {
        XCTAssertEqual(trail(.night).beside(nil), .night)
        XCTAssertEqual(trail(.night).stack(areTwo: true), [])
        // On Now there is no list.
        XCTAssertNil(trail(.piece("a"), list: false).beside(nil))
        XCTAssertEqual(trail(.piece("a"), list: false).stack(areTwo: true), [.piece("a")])
    }

    func testAnotherPieceTakesThePlaceOfTheLast() {
        var trail = self.trail(.gallery("One"), .piece("a"), filter)
        trail.choose(.piece("b"), in: .gallery("One"))
        XCTAssertEqual(trail.steps, [.gallery("One"), .piece("b")])
        trail.choose(.gallery("Two"), in: nil)
        XCTAssertEqual(trail.steps, [.gallery("Two")])
    }

    func testBackWithTwoPages() {
        var trail = self.trail(.gallery("One"), .piece("a"), filter)
        XCTAssertEqual(trail.stack(areTwo: true), [.gallery("One"), filter])
        trail.stackIs([.gallery("One")], areTwo: true)
        XCTAssertEqual(trail.steps, [.gallery("One"), .piece("a")], "The piece is still there")
        trail.stackIs([], areTwo: true)
        XCTAssertEqual(trail.steps, [], "And goes with its gallery")
    }

    func testBackWithOnePage() {
        var trail = self.trail(.gallery("One"), .piece("a"), filter)
        trail.stackIs([.gallery("One"), .piece("a")], areTwo: false)
        XCTAssertEqual(trail.steps, [.gallery("One"), .piece("a")])
        trail.stackIs([.gallery("One")], areTwo: false)
        XCTAssertEqual(trail.steps, [.gallery("One")])
    }

    /// Opened, closed and opened again: the size of the window alone never changes the way.
    func testEveryWayStaysTheSameAndBackEndsAtTheFirstPage() {
        let places: [Place] = [.gallery("One"), .storage, .piece("a"), filter, .night]
        var ways: [[Place]] = [[]]
        for _ in 0..<4 { ways += ways.flatMap { way in places.map { way + [$0] } } }
        for way in Set(ways) {
            for isList in [true, false] {
                for areTwo in [true, false] {
                    var trail = Trail(beginsWithList: isList)
                    way.forEach { trail.open($0) }
                    trail.stackIs(trail.stack(areTwo: areTwo), areTwo: areTwo)
                    XCTAssertEqual(trail.steps, way)
                    var count = 0
                    while !trail.stack(areTwo: areTwo).isEmpty, count < 5 {
                        let before = trail.stack(areTwo: areTwo)
                        trail.stackIs(Array(before.dropLast()), areTwo: areTwo)
                        XCTAssertEqual(trail.stack(areTwo: areTwo), Array(before.dropLast()), "\(way)")
                        count += 1
                    }
                    XCTAssertTrue(trail.stack(areTwo: areTwo).isEmpty, "\(way)")
                }
            }
        }
    }
}
