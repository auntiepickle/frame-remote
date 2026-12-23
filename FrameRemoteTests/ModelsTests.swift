import XCTest
@testable import FrameRemote

final class ModelsTests: XCTestCase {
    private func read(_ json: String) throws -> FrameState {
        try JSONDecoder().decode(FrameState.self, from: Data(json.utf8))
    }

    func testAStateWithOddFields() throws {
        let state = try read(#"""
        {"app":{"version":"9.9","name":"Hall","can":["sharp","tea",4],"pinSet":"maybe"},
         "media":{"screenOn":true,"rotationAssets":12,"nextRotationInSeconds":-1,
           "current":{"key":"Made up/lines.py","title":7,"mtime":1700000000.25,"caps":["games"],"hold":{"loops":2},
                      "filter":"none"},
           "upNext":{"title":"no key"},
           "move":{"id":41,"state":"dancing","action":"next"},
           "playlist":{"selected":["Made up"],"intervalMinutes":5}},
         "ambient":[],
         "progress":{"busy":true,"items":[{"id":"build","seconds":3},7,{"id":"thumbs","progress":0.5}]},
         "somethingNew":{"a":1}}
        """#)
        XCTAssertEqual(state.app?.version, "9.9")
        XCTAssertEqual(state.app?.can, ["sharp", "tea"])
        XCTAssertNil(state.app?.pinSet)
        XCTAssertEqual(state.media?.nextRotationInSeconds, -1)
        XCTAssertEqual(state.media?.current?.key, "Made up/lines.py")
        XCTAssertNil(state.media?.current?.title)
        XCTAssertEqual(state.media?.current?.mtime, 1700000000.25)
        XCTAssertEqual(state.media?.current?.hold, Hold(loops: 2))
        XCTAssertNil(state.media?.current?.filter)
        XCTAssertEqual(state.media?.current?.isGame, true)
        XCTAssertNil(state.media?.upNext)
        XCTAssertEqual(state.media?.move?.id, 41)
        XCTAssertNil(state.media?.move?.state)
        XCTAssertEqual(state.media?.playlist?.selected, ["Made up"])
        XCTAssertNil(state.ambient)
        XCTAssertEqual(state.progress?.items?.items.map { $0.id }, ["build", "thumbs"])
    }

    func testAFrameThatIsStarting() throws {
        let state = try read(#"""
        {"app":{"version":"9.9","starting":true,"phase":"reading the library"},"media":{"screenOn":true},"memory":null,
         "library":{}}
        """#)
        XCTAssertEqual(state.app?.starting, true)
        XCTAssertEqual(state.app?.phase, "reading the library")
        XCTAssertNil(state.media?.current)
    }

    func testEveryStepOfAMove() throws {
        for step in ["asked", "waiting", "building", "up", "failed", "over"] {
            let state = try read(#"{"media":{"move":{"id":1,"state":"\#(step)"}}}"#)
            XCTAssertEqual(state.media?.move?.state?.rawValue, step)
        }
    }

    func testWhatIsKeptSaysNothingPrivate() throws {
        let state = try read(#"""
        {"app":{"version":"9.9"},"media":{"screenOn":true},"config":{"a":"secret one"},"moments":["secret two"],
         "pixel":{"active":true,"text":"secret three","style":"paper"},"nowPlaying":{"takeover":{"showing":true}}}
        """#)
        let data = try JSONEncoder().encode(state.forKeeping)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("secret"), text)
        XCTAssertFalse(text.contains("nowPlaying"), text)
        let kept = try JSONDecoder().decode(FrameState.self, from: data)
        XCTAssertEqual(kept.app?.version, "9.9")
        XCTAssertEqual(kept.media?.screenOn, true)
        XCTAssertEqual(kept.pixel?.active, true)
        XCTAssertEqual(kept.pixel?.style, "paper")
    }

    func testThePieceInSight() throws {
        let plain = #""screenOn":true,"current":{"key":"a"}"#
        XCTAssertEqual(try read(#"{"media":{\#(plain)}}"#).pieceInSight, "a")
        XCTAssertEqual(try read(#"{"media":{\#(plain),"notice":null,"move":{"id":1,"state":"up"}}}"#).pieceInSight, "a")
        for hidden in [
            #"{"media":{"screenOn":false,"current":{"key":"a"}}}"#,
            #"{"media":{\#(plain),"notice":{"kind":"update"}}}"#,
            #"{"media":{\#(plain),"move":{"id":1,"state":"building"}}}"#,
            #"{"media":{\#(plain),"move":{"id":1,"state":"dancing"}}}"#,
            #"{"media":{\#(plain)},"pixel":{"active":true}}"#,
            #"{"media":{\#(plain)},"nowPlaying":{"takeover":{"showing":true}}}"#,
            #"{"media":{\#(plain)},"app":{"starting":true}}"#
        ] {
            XCTAssertNil(try read(hidden).pieceInSight, hidden)
        }
    }

    func testTheAnswerToAChange() throws {
        let answer = try JSONDecoder().decode(Answer.self, from: Data(#"{"ok":true,"move":{"id":7,"key":"a/b.png"}}"#.utf8))
        XCTAssertEqual(answer.ok, true)
        XCTAssertEqual(answer.move?.id, 7)
        XCTAssertNil(answer.move?.state)
    }
}
