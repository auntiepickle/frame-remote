import SwiftUI
import XCTest
@testable import FrameRemote

final class FindPlacesTests: XCTestCase {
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
    private let found = FindPage(title: "Is this your frame?", text: "It shows “Sudden Shower over Shin-Ōhashi Bridge”")
    private let long = FindPage(title: "Can't find your frame", points: ["Something else on your Wi-Fi answers in its place.",
                                                                         "Press the button on top of the frame twice, quickly.",
                                                                         "Then type the address that it shows."])

    private var phone: WallSpace { space(393, 852, top: 59, bottom: 34) }
    private var closed: WallSpace { space(466, 678, bottom: 20, column: .trailing) }
    private var open: WallSpace { space(951, 669, bottom: 20, column: .trailing, folds: [Fold(frame: duoFold, isActive: true)]) }
    private var side: WallSpace { space(852, 393, bottom: 21, sides: 59) }
    private var laptop: WallSpace {
        space(669, 951, top: 30, bottom: 20, folds: [Fold(frame: CGRect(x: 0, y: 455, width: 669, height: 41), isActive: true)])
    }

    // MARK: The places of the design

    func testAnIPhone() {
        let frame = FindPlaces.at(phone, .frame(found), hasDone: false)
        XCTAssertEqual(frame.picture, rect(115, 85, 163, 290))
        XCTAssertEqual(frame.words, rect(28, 403, 337, 289))
        XCTAssertEqual(frame.buttons, rect(28, 704, 337, 104))
        XCTAssertNil(frame.done)

        let address = FindPlaces.at(phone, .address, hasDone: false)
        XCTAssertEqual(address.words, rect(28, 129, 337, 139))
        XCTAssertEqual(address.entry, rect(28, 280, 337, 158))
        XCTAssertEqual(address.buttons, rect(28, 764, 337, 44))
        let typing = FindPlaces.at(phone, .address, hasDone: false, keyboard: 336)
        XCTAssertEqual(typing.words, address.words, "Nothing moves when the keyboard comes")
        XCTAssertEqual(typing.entry, rect(28, 280, 337, 150))
        XCTAssertEqual(typing.buttons.height, 0)

        let pin = FindPlaces.at(phone, .pin, hasDone: true)
        XCTAssertEqual(pin.done, rect(337, 63, 44, 44))
        XCTAssertEqual(pin.words, rect(28, 119, 337, 150))
        XCTAssertEqual(pin.entry, rect(28, 448, 337, 256))
        XCTAssertEqual(pin.buttons, rect(28, 716, 337, 96))
    }

    func testTheStepsKeepTheirPlaces() {
        for one in [phone, closed, open, side, space(375, 667, top: 20)] {
            let first = FindPlaces.at(one, .frame(FindWords.page(FindFlow(), isFirst: true, device: "iPhone")), hasDone: false)
            let last = FindPlaces.at(one, .frame(found), hasDone: false)
            XCTAssertEqual(first, last, "\(one.size)")
        }
    }

    func testTheDuo() {
        let small = FindPlaces.at(closed, .frame(found), hasDone: true)
        XCTAssertEqual(small.picture, rect(134, 46, 134, 238))
        XCTAssertEqual(small.buttons, rect(28, 540, 346, 104))
        XCTAssertNil(small.done, "It is in the column")
        XCTAssertEqual(FindPlaces.at(closed, .pin, hasDone: true).entry, rect(28, 284, 346, 256))

        let bent = FindPlaces.at(open, .frame(found), hasDone: true)
        XCTAssertEqual(bent.picture, WallPlaces.at(open, .whole).wall, "Where the wall will have it")
        XCTAssertEqual(bent.words, rect(512, 203, 359, 140))
        XCTAssertEqual(bent.buttons, rect(512, 363, 359, 104))
        let pin = FindPlaces.at(open, .pin, hasDone: true)
        XCTAssertEqual(pin.words, rect(58, 206, 340, 150))
        XCTAssertEqual(pin.buttons, rect(58, 368, 340, 96))
        XCTAssertEqual(pin.entry, rect(522, 207, 340, 256), "The keys beside the fold")
    }

    func testAnIPhoneOnItsSide() {
        let frame = FindPlaces.at(side, .frame(found), hasDone: false)
        XCTAssertEqual(frame.picture, rect(59, 0, 221, 393))
        XCTAssertEqual(frame.words, rect(328, 60, 400, 140))
        XCTAssertEqual(frame.buttons, rect(328, 220, 400, 104))
        XCTAssertEqual(FindPlaces.at(side, .pin, hasDone: true).entry, rect(450, 91, 323, 256))
        let typing = FindPlaces.at(side, .address, hasDone: false, keyboard: 210)
        XCTAssertEqual(typing.words, rect(79, 25, 323, 135))
        XCTAssertEqual(typing.entry, rect(450, 25, 323, 150))
    }

    func testAPhoneBentLikeALaptop() {
        let pin = FindPlaces.at(laptop, .pin, hasDone: true)
        XCTAssertEqual(pin.words, rect(135, 162, 400, 150), "Above")
        XCTAssertEqual(pin.entry, rect(135, 561, 400, 256), "And below the fold")
        let typing = FindPlaces.at(laptop, .address, hasDone: true, keyboard: 336)
        XCTAssertEqual(typing.entry, rect(135, 251, 400, 150))
    }

    func testTheLargestLetters() {
        let large = space(393, 852, top: 59, bottom: 34, large: true, letters: 2)
        XCTAssertEqual(FindPlaces.at(large, .frame(found), hasDone: false).list, rect(0, 59, 393, 793))
        XCTAssertEqual(FindPlaces.at(large, .pin, hasDone: true).list, rect(0, 111, 393, 741), "Below the way back")
        XCTAssertEqual(FindPlaces.at(large, .address, hasDone: true, keyboard: 336).list, rect(0, 111, 393, 405))
        XCTAssertNil(FindPlaces.at(large, .pin, hasDone: true).entry)
    }

    /// At ordinary sizes nothing scrolls on any device.
    func testOrdinaryLettersNeedNoList() {
        let all = [phone, closed, open, side, laptop, space(375, 667, top: 20), space(320, 568, top: 20), space(667, 375),
                   space(440, 956, top: 62, bottom: 34), space(1376, 1032, top: 24, bottom: 20), space(1032, 1376, top: 24, bottom: 20)]
        for one in all {
            for page in [FindPlaces.Page.frame(found), .frame(long), .address, .pin] {
                XCTAssertNil(FindPlaces.at(one, page, hasDone: true).list, "\(one.size) \(page)")
            }
        }
    }

    // MARK: Every window

    func testEveryWindow() {
        for width in stride(from: CGFloat(320), through: 1376, by: 48) {
            for height in stride(from: CGFloat(320), through: 1376, by: 56) {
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
        for large in [false, true] {
            for column in [nil, .leading, .trailing] as [HorizontalEdge?] {
                let letters: CGFloat = large ? 2 : 1
                let upright = [Fold(frame: duoFold, isActive: true)]
                let lying = [Fold(frame: CGRect(x: 0, y: 455, width: 669, height: 41), isActive: true)]
                look(at: space(951, 669, bottom: 20, column: column, large: large, letters: letters, folds: upright))
                look(at: space(669, 951, bottom: 20, column: column, large: large, letters: letters, folds: lying))
                look(at: space(475, 669, bottom: 20, column: column, large: large, letters: letters, folds: upright))
            }
        }
    }

    private func look(at space: WallSpace, line: UInt = #line) {
        for hasDone in [false, true] {
            check(FindPlaces.at(space, .frame(found), hasDone: hasDone), space, line)
            check(FindPlaces.at(space, .frame(long), hasDone: hasDone), space, line)
            check(FindPlaces.at(space, .pin, hasDone: hasDone), space, line)
            check(FindPlaces.at(space, .address, hasDone: hasDone), space, line)
            check(FindPlaces.at(space, .address, hasDone: hasDone, keyboard: 260), space, line, keyboard: 260)
        }
    }

    private func check(_ places: FindPlaces, _ space: WallSpace, _ line: UInt, keyboard: CGFloat = 0) {
        let window = "\(space.size) \(space.safe) \(space.letters)"
        let all = [places.picture, places.words, places.entry, places.buttons, places.done, places.list].compactMap { $0 }
            .filter { $0.width > 0 && $0.height > 0 }
        let left = space.safe.leading, right = space.size.width - space.safe.trailing
        for (at, one) in all.enumerated() {
            if one.minX < left || one.maxX > right || one.minY < 0 || one.maxY > space.size.height {
                XCTFail("\(one) leaves \(window)", line: line)
            }
            if one != places.picture, one.minY < space.safe.top { XCTFail("\(one) lies below the clock of \(window)", line: line) }
            for fold in space.folds where fold.isActive && one.intersects(fold.frame) {
                XCTFail("\(one) lies over the fold of \(window)", line: line)
            }
            for other in all[(at + 1)...] where one.intersects(other) {
                XCTFail("\(one) lies over \(other) in \(window)", line: line)
            }
        }
        if let entry = places.entry, keyboard > 0, entry.maxY > space.size.height - keyboard {
            XCTFail("\(entry) lies below the keyboard of \(window)", line: line)
        }
    }
}
