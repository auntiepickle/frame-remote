import XCTest
@testable import FrameRemote

final class PieceTimeTests: XCTestCase {
    private let night = Gallery(name: "Night", keys: ["a", "b"], intervalMinutes: 30)
    private let shores = Gallery(name: "Shores", keys: ["b", "c"])
    private let hills = Gallery(name: "Hills", keys: ["c", "d"])

    private func made(_ hanging: [String]?, _ minutes: Double? = 15) -> CollectionWall {
        CollectionWall(hanging: hanging, galleries: [night, shores, hills], minutes: minutes)
    }

    private func picture(_ key: PieceKey, _ hold: Hold? = nil) -> Piece { Piece(key: key, type: "image", hold: hold) }
    private func scene(_ key: PieceKey, _ hold: Hold? = nil) -> Piece { Piece(key: key, type: "scene", hold: hold) }

    // MARK: What can be chosen

    func testChoices() {
        XCTAssertEqual(PieceTime.choices(isGame: false).map { $0.title }, ["As the gallery", "5 min", "15 min", "1 hour"])
        XCTAssertEqual(PieceTime.choices(isGame: false).map { $0.hold },
                       [Hold(), Hold(seconds: 300), Hold(seconds: 900), Hold(seconds: 3600)])
        XCTAssertEqual(PieceTime.choices(isGame: true).map { $0.title }, ["As the gallery", "1 game", "3 games", "5 games"])
        XCTAssertEqual(PieceTime.choices(isGame: true).map { $0.hold }, [Hold(), Hold(games: 1), Hold(games: 3), Hold(games: 5)])
    }

    func testIntervalsHoldTheOneInUse() {
        XCTAssertEqual(PieceTime.intervals(now: 15), [5, 10, 15, 30, 60, 180])
        XCTAssertEqual(PieceTime.intervals(now: 20), [5, 10, 15, 20, 30, 60, 180])
        XCTAssertEqual(PieceTime.intervals(now: nil), [5, 10, 15, 30, 60, 180])
        XCTAssertEqual(PieceTime.intervals(now: 0), [5, 10, 15, 30, 60, 180])
    }

    // MARK: What holds now

    func testItsOwnTimeGoesFirst() {
        let wall = made(["Shores"])
        XCTAssertNil(PieceTime.now("b", picture("b", Hold(seconds: 300)), nil, wall), "The chosen field says it")
        XCTAssertEqual(PieceTime.now("b", picture("b", Hold(seconds: 600)), nil, wall), "10 min", "No field does")
        XCTAssertEqual(PieceTime.now("b", scene("b", Hold(loops: 2)), nil, wall), "2 loops", "Set elsewhere, and not offered here")
        let current = FrameState.Current(key: "b", hold: Hold(seconds: 900))
        XCTAssertNil(PieceTime.now("b", picture("b"), current, wall), "The state is newer than the list")
        XCTAssertEqual(PieceTime.own(picture("b"), current), Hold(seconds: 900))
    }

    func testTheGallerysTime() {
        XCTAssertEqual(PieceTime.now("b", picture("b"), nil, made(["Shores"])), "15 min, as the gallery")
        XCTAssertEqual(PieceTime.now("b", picture("b"), nil, made([])), "15 min, as the gallery")
        XCTAssertEqual(PieceTime.now("a", picture("a"), nil, made(["Night"], 30)), "30 min, as the gallery")
        XCTAssertEqual(PieceTime.now("a", picture("a"), nil, made(["Shores"])), "30 min, as the gallery", "It does not hang")
        XCTAssertEqual(PieceTime.now("d", picture("d"), nil, made(["Shores"])), "15 min, as the gallery")
        let current = FrameState.Current(key: "a")
        XCTAssertEqual(PieceTime.now("a", picture("a"), current, made(["Shores"])), "15 min, as the gallery", "Hung by hand")
    }

    func testWhatNobodyKnowsIsNotSaid() {
        XCTAssertNil(PieceTime.now("b", picture("b"), nil, made(["Hills"])), "Its galleries have different times")
        XCTAssertNil(PieceTime.now("d", picture("d"), nil, made(["Night"], 30)), "The wall's own time is not the one in use")
        XCTAssertNil(PieceTime.now("x", picture("x"), nil, made(["Night"])))
        XCTAssertNil(PieceTime.now("b", picture("b"), nil, made(["Shores"], nil)))
    }

    /// A drawn piece can bring its time along, which goes before the gallery's.
    func testADrawnPiece() {
        XCTAssertNil(PieceTime.now("b", scene("b"), nil, made(["Shores"])))
        let own = FrameState.Current(key: "b", hold: Hold(games: 1), holdSource: "scene")
        XCTAssertEqual(PieceTime.now("b", scene("b"), own, made(["Shores"])), "Usually 1 game")
        XCTAssertNil(PieceTime.own(scene("b"), own), "Nobody has set it")
        let set = FrameState.Current(key: "b", hold: Hold(games: 3), holdSource: "piece")
        XCTAssertEqual(PieceTime.now("b", scene("b"), set, made(["Shores"])), "3 games", "Set a moment ago, and not in the list yet")
        XCTAssertEqual(PieceTime.now("b", scene("b"), FrameState.Current(key: "b"), made(["Shores"])), "15 min, as the gallery")
    }

    func testAnEmptyTimeIsNone() {
        XCTAssertNil(PieceTime.own(picture("b", Hold()), nil))
        XCTAssertEqual(PieceTime.now("b", picture("b", Hold()), nil, made(["Shores"])), "15 min, as the gallery")
    }

    // MARK: Words

    func testWords() {
        XCTAssertEqual(PieceTime.text(Hold(loops: 1)), "1 loop")
        XCTAssertEqual(PieceTime.text(Hold(seconds: 45)), "45 sec")
        XCTAssertEqual(PieceTime.text(Hold(seconds: 60)), "1 min")
        XCTAssertEqual(PieceTime.text(Hold(seconds: 90)), "90 sec")
        XCTAssertEqual(PieceTime.text(Hold(seconds: 5400)), "1 h 30 min")
        XCTAssertEqual(PieceTime.text(Hold(seconds: 86_400)), "24 hours")
        XCTAssertNil(PieceTime.text(Hold()))
        XCTAssertEqual(PieceTime.text(minutes: 60), "1 hour")
        XCTAssertEqual(PieceTime.text(minutes: 0.5), "30 sec")
        XCTAssertNil(PieceTime.text(minutes: 0))
        XCTAssertNil(PieceTime.text(minutes: .infinity))
    }
}
