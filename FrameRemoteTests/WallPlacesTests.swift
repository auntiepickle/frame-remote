import SwiftUI
import XCTest
@testable import FrameRemote

final class WallPlacesTests: XCTestCase {
    private func space(_ width: CGFloat, _ height: CGFloat, top: CGFloat = 0, bottom: CGFloat = 0, sides: CGFloat = 0,
                       column: HorizontalEdge? = nil, large: Bool = false, letters: CGFloat = 1, folds: [Fold] = []) -> WallSpace {
        WallSpace(size: CGSize(width: width, height: height),
                  safe: EdgeInsets(top: top, leading: column == .leading ? 64 : sides, bottom: bottom,
                                   trailing: column == .trailing ? 64 : sides),
                  column: column, isLargeText: large, letters: letters, folds: folds)
    }

    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    private let duoFold = CGRect(x: 455, y: 0, width: 41, height: 669)

    // MARK: The places of the design

    func testIPhonesTouched() {
        let all: [(space: WallSpace, wall: CGRect, actions: CGFloat, row: CGFloat)] = [
            (space(393, 852, top: 59, bottom: 34), rect(60, 63, 273, 486), 702, 776),
            (space(440, 956, top: 62, bottom: 34), rect(58, 66, 324, 576), 806, 880),
            (space(390, 844, top: 47, bottom: 34), rect(58, 51, 274, 487), 694, 768)
        ]
        for one in all {
            let places = WallPlaces.at(one.space, .touched)
            XCTAssertEqual(places.form, .upright)
            XCTAssertTrue(places.canRest)
            XCTAssertEqual(places.wall, one.wall)
            XCTAssertEqual(places.actions, rect(12, one.actions, one.space.size.width - 24, 64))
            XCTAssertEqual(places.row, rect(12, one.row, one.space.size.width - 24, 50))
            XCTAssertEqual(places.label?.height, 133)
            XCTAssertNil(places.list)
            XCTAssertNil(places.capsule)
        }
    }

    func testAnIPhoneAtRest() {
        let phone = space(393, 852, top: 59, bottom: 34)
        let rest = WallPlaces.at(phone, .rest)
        XCTAssertEqual(rest.wall, rect(0, 0, 393, 852))
        XCTAssertEqual(rest.held, rect(43, 106, 307, 546))
        XCTAssertEqual(rest.running, rect(43, 659, 307, 2))
        XCTAssertEqual(rest.row.minY, 776)
        XCTAssertEqual(rest.capsule?.minY, 712)
        XCTAssertNil(rest.actions)
        XCTAssertNil(rest.label)
        XCTAssertNil(rest.fill)

        let whole = WallPlaces.at(phone, .whole)
        XCTAssertEqual(whole.wall, rect(8, 59, 377, 670))
        XCTAssertEqual(whole.small, rect(12, 735, 369, 30))
        XCTAssertEqual(whole.row, rest.row, "The row stays where it is")
    }

    func testTheDuoClosed() {
        let duo = space(466, 678, bottom: 20, column: .trailing)
        let touched = WallPlaces.at(duo, .touched)
        XCTAssertEqual(touched.wall, rect(97, 24, 208, 370))
        XCTAssertEqual(touched.actions?.minY, 538)
        XCTAssertEqual(touched.row, rect(12, 612, 378, 50))
        XCTAssertNil(touched.fill, "It stands in the column")

        let rest = WallPlaces.at(duo, .rest)
        XCTAssertEqual(rest.wall, rect(0, 0, 402, 678))
        XCTAssertEqual(rest.held, rect(44, 26, 314, 558))
        XCTAssertEqual(rest.running.minY, 605, "Not behind the capsule")

        let left = WallPlaces.at(space(466, 678, bottom: 20, column: .leading), .rest)
        XCTAssertEqual(left.wall, rect(64, 0, 402, 678))
    }

    /// Open and held upright: iOS's column is there, too, and the words keep the measure of a phone.
    func testTheDuoOpenAndUpright() {
        let duo = space(669, 951, bottom: 20, column: .trailing)
        let touched = WallPlaces.at(duo, .touched)
        XCTAssertEqual(touched.form, .upright)
        XCTAssertEqual(touched.wall, rect(122, 24, 362, 643))
        XCTAssertEqual(touched.label, rect(77, 679, 452, 124))
        XCTAssertEqual(touched.actions, rect(65, 811, 476, 64))
        XCTAssertEqual(touched.row, rect(65, 885, 476, 50))
        XCTAssertEqual(WallPlaces.at(duo, .rest).wall, rect(0, 0, 605, 951))
        XCTAssertNil(WallPlaces.at(duo, .rest).fill, "Nothing but the picture and the row")
    }

    func testTheDuoOpen() {
        for isBent in [false, true] {
            let fold = Fold(frame: duoFold, isActive: isBent)
            let places = WallPlaces.at(space(951, 669, bottom: 20, column: .trailing, folds: [fold]), .rest)
            XCTAssertEqual(places.form, .beside)
            XCTAssertFalse(places.canRest)
            XCTAssertEqual(places.wall, rect(51, 20, 354, 629))
            XCTAssertEqual(places.row, isBent ? rect(512, 603, 359, 50) : rect(471, 603, 400, 50))
            XCTAssertEqual(places.label?.minX, places.row.minX)
            XCTAssertEqual(places.actions?.minY, places.label.map { $0.maxY + 6 })
            XCTAssertEqual(places.page.minY, places.label.map { $0.maxY + 4 }, "A page leaves the name of what hangs")
            XCTAssertEqual(places.page.maxY, 595)
            XCTAssertEqual(places.details, isBent ? rect(512, 233, 359, 358) : rect(471, 233, 400, 358))
            XCTAssertFalse(places.hasPlaceForPage)
        }
    }

    func testTheIPad() {
        let places = WallPlaces.at(space(1376, 1032, top: 24, bottom: 20), .rest)
        XCTAssertEqual(places.wall, rect(0, 0, 580, 1032))
        XCTAssertEqual(places.row, rect(628, 956, 340, 50))
        XCTAssertEqual(places.label?.minY, 40)
        XCTAssertEqual(places.actions?.minY, places.label.map { $0.maxY + 6 })
        XCTAssertEqual(places.page.minX, 1004, "A page stands beside the words")
        XCTAssertTrue(places.hasPlaceForPage)
        XCTAssertEqual(places.details, rect(628, 257, 340, 687))
    }

    func testAnIPhoneOnItsSide() {
        for (width, height, sides, bottom) in [(852, 393, 59, 21), (956, 440, 62, 21), (667, 375, 0, 0), (568, 320, 0, 0)] {
            let places = WallPlaces.at(space(CGFloat(width), CGFloat(height), bottom: CGFloat(bottom), sides: CGFloat(sides)), .rest)
            XCTAssertEqual(places.form, .beside, "\(width)")
            XCTAssertEqual(places.wall.minX, CGFloat(sides))
            XCTAssertEqual(places.wall.height, CGFloat(height))
            XCTAssertNotNil(places.actions, "\(width)")
            XCTAssertNil(places.details, "\(width): the name leads to a panel instead")
        }
    }

    func testTheLargestLetters() {
        let places = WallPlaces.at(space(393, 852, top: 59, bottom: 34, large: true), .touched)
        XCTAssertEqual(places.wall, rect(117, 63, 160, 284))
        XCTAssertEqual(places.list, rect(12, 361, 369, 405))
        XCTAssertNil(places.label)
        XCTAssertNil(places.actions)
    }

    func testAPanel() throws {
        let frame = WallPlaces.Step.panel(Panel(height: 338, share: 0.6, isShort: true))
        let piece = WallPlaces.Step.panel(Panel(height: 520, share: 0.55, hidesName: true))
        let phone = space(393, 852, top: 59, bottom: 34)
        XCTAssertEqual(WallPlaces.at(phone, frame).wall, rect(98, 63, 197, 351))
        XCTAssertEqual(WallPlaces.at(phone, frame).panel, rect(12, 428, 369, 338))
        XCTAssertEqual(WallPlaces.at(phone, piece).wall, rect(114, 63, 166, 295))
        XCTAssertEqual(WallPlaces.at(phone, piece).panel, rect(12, 372, 369, 394))
        XCTAssertNil(WallPlaces.at(phone, piece).label)
        // On a small phone a short panel is whole, and on the smallest the picture gives way for it as far as 150.
        XCTAssertEqual(WallPlaces.at(space(375, 667, top: 20), frame).panel, rect(12, 253, 351, 338))
        XCTAssertEqual(WallPlaces.at(space(320, 568, top: 20), frame).panel, rect(12, 188, 296, 304))
        XCTAssertEqual(WallPlaces.at(space(320, 568, top: 20), frame).wall, rect(118, 24, 84, 150))

        let open = space(951, 669, bottom: 20, column: .trailing, folds: [Fold(frame: duoFold, isActive: true)])
        XCTAssertEqual(WallPlaces.at(open, frame).panel, rect(504, 155, 375, 338), "Below the name of what hangs")
        XCTAssertEqual(WallPlaces.at(open, piece).panel, rect(504, 16, 375, 520), "In the place of that name")

        // The iPad has room for a panel and the page from which it was opened.
        let iPad = WallPlaces.at(space(1376, 1032, top: 24, bottom: 20), piece)
        let panel = try XCTUnwrap(iPad.panel)
        XCTAssertFalse(crosses(iPad.page, panel))
    }

    /// A line above the list makes the panel higher, and one with little on it leaves the picture more room.
    func testPanelsOfOtherHeights() throws {
        let phone = space(393, 852, top: 59, bottom: 34)
        var frame = try XCTUnwrap(Place.frame.panel)
        frame.height += Panel.line
        XCTAssertEqual(WallPlaces.at(phone, .panel(frame)).panel, rect(12, 352, 369, 414))
        XCTAssertEqual(WallPlaces.at(phone, .panel(try XCTUnwrap(Place.connection.panel))).panel, rect(12, 376, 369, 390))
        let stored = WallPlaces.at(phone, .panel(.stored))
        XCTAssertEqual(stored.panel, rect(12, 506, 369, 260))
        XCTAssertGreaterThan(stored.wall.width, WallPlaces.at(phone, .panel(frame)).wall.width)
    }

    func testEachPanelHasItsOwnTitle() {
        XCTAssertEqual([Place.frame, .more, .connection].map { $0.title }, ["Frame", "More settings", "Connection"])
    }

    func testAPhoneBentLikeALaptop() {
        let fold = Fold(frame: CGRect(x: 0, y: 455, width: 669, height: 41), isActive: true)
        let places = WallPlaces.at(space(669, 951, top: 30, bottom: 20, folds: [fold]), .rest)
        XCTAssertEqual(places.form, .above)
        XCTAssertFalse(places.canRest)
        XCTAssertLessThan(places.wall.maxY, 455)
        XCTAssertGreaterThan(places.label?.minY ?? 0, 496)
        XCTAssertEqual(WallPlaces.at(space(669, 951, top: 30, bottom: 20, folds: [Fold(frame: fold.frame, isActive: false)]), .rest).form,
                       .upright)
    }

    func testTheBarSharesItsWidth() {
        XCTAssertEqual(Shares.widths([70, 40, 40], in: 180), [80, 50, 50])
        XCTAssertEqual(Shares.widths([80, 40, 40], in: 80), [40, 20, 20], "Too little for all")
        XCTAssertEqual(Shares.widths([], in: 80), [])
    }

    // MARK: Every window

    func testEveryWindow() {
        for width in stride(from: CGFloat(320), through: 1376, by: 48) {
            for height in stride(from: CGFloat(480), through: 1376, by: 56) {
                for column in [nil, .leading, .trailing] as [HorizontalEdge?] {
                    for (top, bottom) in [(0, 0), (59, 34), (24, 20)] {
                        for (large, letters) in [(false, 1.0), (false, 1.35), (true, 2.0)] {
                            look(at: space(width, height, top: column == nil ? CGFloat(top) : 0, bottom: CGFloat(bottom), column: column,
                                           large: large, letters: CGFloat(letters)))
                        }
                    }
                }
            }
        }
    }

    func testNothingLiesOverABentFold() {
        let upright = Fold(frame: duoFold, isActive: true)
        let lying = Fold(frame: CGRect(x: 0, y: 455, width: 669, height: 41), isActive: true)
        for large in [false, true] {
            look(at: space(951, 669, bottom: 20, column: .trailing, large: large, folds: [upright]))
            look(at: space(951, 669, bottom: 20, column: .leading, large: large, folds: [upright]))
            look(at: space(951, 669, top: 24, bottom: 20, large: large, folds: [upright]))
            look(at: space(669, 951, top: 30, bottom: 20, large: large, folds: [lying]))
            // One half of the screen, with the fold at its rim.
            look(at: space(475, 669, bottom: 20, large: large, folds: [Fold(frame: rect(455, 0, 20, 669), isActive: true)]))
            look(at: space(475, 669, bottom: 20, large: large, folds: [Fold(frame: rect(0, 0, 20, 669), isActive: true)]))
        }
    }

    private func look(at space: WallSpace, line: UInt = #line) {
        for step in [WallPlaces.Step.rest, .whole, .touched, .panel(Panel(height: 338, share: 0.6, isShort: true)),
                     .panel(Panel(height: 520, share: 0.55, hidesName: true)), .panel(.stored)] {
            let places = WallPlaces.at(space, step)
            let window = CGRect(origin: .zero, size: space.size)
            let isAlone = places.canRest && (step == .rest || step == .whole)
            // Only put together when something is wrong.
            func name() -> String { "\(space.size.width) x \(space.size.height), \(step), \(space)" }

            var all = [("wall", places.wall), ("held", places.held), ("running", places.running), ("row", places.row),
                       ("page", places.page)]
            for (part, place) in [("label", places.label), ("actions", places.actions), ("list", places.list), ("fill", places.fill),
                                  ("details", places.details), ("capsule", places.capsule), ("small", places.small),
                                  ("panel", places.panel), ("message", places.message)] {
                if let place { all.append((part, place)) }
            }
            for (part, place) in all {
                XCTAssertTrue(window.contains(place) && place.width > 0 && place.height > 0, "\(part) \(place) in \(name())", line: line)
                for fold in space.folds where fold.isActive && !isAlone {
                    XCTAssertFalse(crosses(place, fold.frame), "\(part) over the fold in \(name())", line: line)
                }
            }

            if !(places.canRest && step == .rest) {
                XCTAssertGreaterThanOrEqual(places.wall.width, places.panel == nil ? 140 : 60, name(), line: line)
                XCTAssertEqual(places.wall.height, places.wall.width * 16 / 9, accuracy: 1.01, name(), line: line)
            }

            // The capsule and the row float over a picture that fills the window; everything else stands free.
            var free: [(String, CGRect?)] = [("fill", places.fill), ("row", places.row), ("panel", places.panel)]
            // What a panel covers is not shown.
            if places.panel == nil {
                free += [("label", places.label), ("actions", places.actions), ("list", places.list), ("details", places.details)]
            }
            if places.hasPlaceForPage { free.append(("page", places.page)) }
            if !isAlone { free.append(("wall", places.wall)) }
            let parts = free.compactMap { part, place in place.map { (part, $0) } }
            for (at, one) in parts.enumerated() {
                for other in parts[(at + 1)...] {
                    XCTAssertFalse(crosses(one.1, other.1), "\(one.0) over \(other.0) in \(name())", line: line)
                }
            }
            for other in [places.row, places.capsule].compactMap({ $0 }) {
                XCTAssertFalse(crosses(places.running, other), "The line in \(name())", line: line)
            }
            if let small = places.small {
                XCTAssertFalse(crosses(small, places.row) || crosses(small, places.wall), "The small line in \(name())", line: line)
            }
            // At rest there is neither, touched there is one of them.
            if places.panel == nil { XCTAssertEqual(places.actions != nil || places.list != nil, !isAlone, name(), line: line) }
            if let list = places.list { XCTAssertGreaterThanOrEqual(list.height, 60, name(), line: line) }
        }
    }

    /// To touch is not to cross.
    private func crosses(_ one: CGRect, _ other: CGRect) -> Bool {
        one.minX < other.maxX && other.minX < one.maxX && one.minY < other.maxY && other.minY < one.maxY
    }
}
