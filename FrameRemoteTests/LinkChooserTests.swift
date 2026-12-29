import XCTest
@testable import FrameRemote

final class LinkChooserTests: XCTestCase {
    private let home = FrameAddress(host: "eo2.local")
    private let away = FrameAddress(host: "10.0.0.9")

    private actor Asked {
        var list: [FrameAddress] = []
        func add(_ address: FrameAddress) { list.append(address) }
    }

    private func hallRecord(id: String? = nil) -> FrameRecord {
        FrameRecord(name: "Hall", home: home, away: away, frameID: id)
    }

    private func state(_ name: String, id: String? = nil) -> FrameState {
        FrameState(app: FrameState.App(version: "9.9", name: name, id: id), media: FrameState.Media())
    }

    /// Longer than any test takes: whoever waits for it was cancelled.
    private static func never() async throws -> FrameState {
        try await Task.sleep(for: .seconds(600))
        throw FrameError.noAnswer
    }

    func testTheOtherOneIsAskedAtOnceWhenTheFirstFails() async throws {
        let hall = state("Hall")
        for dead in [home, away] {
            let (address, _) = try await LinkChooser.choose(hallRecord(), last: dead, headStart: .seconds(600)) { address in
                if address == dead { throw FrameError.noAnswer }
                return hall
            }
            XCTAssertEqual(address, dead == home ? away : home)
        }
    }

    func testTheLastOneIsAskedFirstAndAlone() async throws {
        let hall = state("Hall"), asked = Asked()
        let (address, _) = try await LinkChooser.choose(hallRecord(), last: away, headStart: .seconds(600)) { address in
            await asked.add(address)
            return hall
        }
        XCTAssertEqual(address, away)
        let list = await asked.list
        XCTAssertEqual(list, [away])
    }

    func testTheOtherOneIsAskedWhenTheFirstIsSlow() async throws {
        let hall = state("Hall"), home = self.home
        let (address, _) = try await LinkChooser.choose(hallRecord(), last: nil, headStart: .milliseconds(10)) { address in
            if address == home { return try await LinkChooserTests.never() }
            return hall
        }
        XCTAssertEqual(address, away)
    }

    /// Its name, its number at home, and the way from elsewhere: each has its turn.
    func testThreeAddresses() async throws {
        let hall = state("Hall"), number = FrameAddress(host: "10.0.0.5"), away = self.away, asked = Asked()
        var record = hallRecord()
        record.number = number
        for (last, headStart) in [(number, Duration.seconds(600)), (home, .milliseconds(10))] {
            let isSlow = last == home
            let (address, _) = try await LinkChooser.choose(record, last: last, headStart: headStart) { address in
                await asked.add(address)
                if address == away { return hall }
                if isSlow { return try await LinkChooserTests.never() }
                throw FrameError.noAnswer
            }
            XCTAssertEqual(address, away)
        }
        let list = await asked.list
        XCTAssertEqual(list, [number, home, away, home, number, away])
    }

    func testTheReasonThatTellsMoreIsGiven() async {
        let home = self.home
        do {
            _ = try await LinkChooser.choose(hallRecord(), last: nil) { address in
                throw address == home ? FrameError.unknownName : FrameError.noAnswer
            }
            XCTFail("Nobody answered")
        } catch {
            XCTAssertEqual(error as? FrameError, .unknownName)
        }
    }

    func testAnotherFrameIsNotTaken() async {
        let other = state("Hall", id: "eo2-ffff")
        do {
            _ = try await LinkChooser.choose(hallRecord(id: "eo2-1a2b"), last: nil) { _ in other }
            XCTFail("That is another frame")
        } catch {
            XCTAssertEqual(error as? FrameError, .notAFrame)
        }
    }

    func testTheRightOneWinsOverAnotherName() async throws {
        let hall = state("Hall"), kitchen = state("Kitchen"), home = self.home
        let (address, _) = try await LinkChooser.choose(hallRecord(), last: nil, headStart: .seconds(600)) { address in
            address == home ? kitchen : hall
        }
        XCTAssertEqual(address, away)
    }

    func testAFrameWithANewNameStaysWithinReach() async throws {
        let renamed = state("Kitchen"), home = self.home
        let (address, found) = try await LinkChooser.choose(hallRecord(), last: nil) { address in
            if address == home { return renamed }
            throw FrameError.noAnswer
        }
        XCTAssertEqual(address, home)
        XCTAssertFalse(LinkChooser.isSame(found, as: hallRecord()))
    }

    func testCancelling() async {
        let record = hallRecord()
        let task = Task {
            try await LinkChooser.choose(record, last: nil) { _ in try await LinkChooserTests.never() }
        }
        task.cancel()
        switch await task.result {
        case .success: XCTFail("There was no answer to give")
        case .failure(let error): XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    func testTheIdCountsMoreThanTheName() {
        XCTAssertTrue(LinkChooser.isSame(state("New name", id: "eo2-1a2b"), as: hallRecord(id: "eo2-1a2b")))
        XCTAssertFalse(LinkChooser.isSame(state("Hall", id: "eo2-ffff"), as: hallRecord(id: "eo2-1a2b")))
        XCTAssertTrue(LinkChooser.isSame(state("Hall", id: "eo2-1a2b"), as: hallRecord()))
        XCTAssertFalse(LinkChooser.isSame(state("Hall"), as: hallRecord(id: "eo2-1a2b")), "It has shown an id before")
        XCTAssertFalse(LinkChooser.isSame(FrameState(), as: hallRecord()))
    }

    /// The frame's own setting is "", and its record has to have some name.
    func testAFrameThatNobodyNamedIsTheSame() {
        let record = FrameRecord(name: FrameRecord.unnamed, home: home)
        XCTAssertTrue(LinkChooser.isSame(state(""), as: record))
        XCTAssertTrue(LinkChooser.isSame(FrameState(app: FrameState.App(version: "9.9")), as: record))
        XCTAssertFalse(LinkChooser.isSame(state("Hall"), as: record))
        XCTAssertFalse(LinkChooser.isSame(state(""), as: hallRecord()))
    }
}
