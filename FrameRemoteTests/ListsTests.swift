import XCTest
@testable import FrameRemote

final class ListsTests: XCTestCase {
    private func read<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func thereAndBack<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    func testGroupsNobodyHasHeardOfComeAsSent() throws {
        let list = try read(CollectionList.self, #"""
        {"wings":[
           {"id":"zebra","name":"Stripes","line":"All of them","galleries":[
              {"name":"Thin, and thick","count":2,"covers":[{"key":"a/1.png","t":5},{"key":"web:1"},{"t":3}],"onWall":true},
              {"count":4}]},
           "odd",
           {"id":"apple","galleries":[]}],
         "orders":[{"id":"x"}],"onWall":3}
        """#)
        XCTAssertEqual(list.groups.map { $0.id }, ["zebra", "apple"])
        XCTAssertEqual(list.groups[1].name, "apple")
        XCTAssertEqual(list.groups[0].galleries.map { $0.name }, ["Thin, and thick"])
        XCTAssertEqual(list.groups[0].galleries[0].covers, [Gallery.Cover(key: "a/1.png", t: 5), Gallery.Cover(key: "web:1")])
        XCTAssertEqual(try thereAndBack(list), list)
    }

    func testADocumentWithoutGroupsIsNone() {
        XCTAssertThrowsError(try read(CollectionList.self, "{}"))
    }

    func testTheLibraryIsOneRow() throws {
        let library = try read(Library.self, #"""
        {"albums":[
           {"name":"One","files":[
              {"key":"One/a.png","mtime":5,"size":812,"type":"image",
               "medium":"moving","wing":"zebra","when":{"parts":["evening"]}},
              {"name":"no key"},
              {"key":"One/b.py#second","games":true,"favourite":"often"}]},
           {"name":"Empty"},
           {"name":"Two","files":[{"key":"Two/c.py","caps":["cartridges","new"]}]}],
         "stats":{}}
        """#)
        XCTAssertEqual(library.albums, ["One", "Empty", "Two"])
        XCTAssertEqual(library.pieces.map { $0.key }, ["One/a.png", "One/b.py#second", "Two/c.py"])
        XCTAssertEqual(library.pieces.map { $0.isGame }, [false, true, true])
        XCTAssertEqual(library.pieces.map { $0.moves }, [true, false, false])
        XCTAssertEqual(library.pieces.map { $0.isOneOfSeveral }, [false, true, false])
        XCTAssertEqual(library.pieces.map { $0.isPicture }, [true, false, false])
        XCTAssertEqual(library.pieces[0].size, 812)
        XCTAssertTrue(library.pieces[2].holdsCartridges)
        XCTAssertNil(library.pieces[1].favourite)
        XCTAssertEqual(library.pieces[0].when, .object(["parts": .array([.string("evening")])]))
        XCTAssertEqual(try thereAndBack(library), library)
    }

    func testFilters() throws {
        let filters = try read(Filters.self, #"""
        {"families":[{"id":"f","name":"Family"}],
         "filters":[{"id":"","name":"Original"},{"id":"dots","name":"Dots","family":"f"},{"name":"no id"}],
         "current":"dots","effects":{"dots":{"applies":"all","parts":[]},"odd":3}}
        """#)
        XCTAssertEqual(filters.filters.map { $0.id }, ["", "dots"])
        XCTAssertEqual(filters.current, "dots")
        XCTAssertEqual(filters.effects, ["dots": FilterEffect(applies: "all")])
        XCTAssertEqual(try thereAndBack(filters), filters)
    }

    func testNoteStyles() throws {
        let notes = try read(NoteStyles.self, #"{"styles":[{"id":"paper","name":"Paper"},{}],"effects":7,"style":"paper"}"#)
        XCTAssertEqual(notes.styles, [NoteChoice(id: "paper", name: "Paper")])
        XCTAssertEqual(notes.effects, [])
        XCTAssertEqual(notes.style, "paper")
        XCTAssertEqual(try thereAndBack(notes), notes)
    }

    func testCartridges() throws {
        let ready = try read(Cartridge.self, #"{"title":"Example","system":"toy","id":"c1","until":9}"#)
        XCTAssertEqual(ready.id, "c1")
        let missing = try read(Cartridge.self, #"{"title":"Example","system":"toy","id":null}"#)
        XCTAssertNil(missing.cartridgeID)
        XCTAssertEqual(missing.id, "toy/Example")
    }

    func testSettings() throws {
        let settings = FrameSettings(try read([String: JSONValue].self, #"""
        {"name":"Hall","intervalMinutes":5,"quietHours":["23:00-07:00"],"web":{"extraHosts":["10.0.0.9"],"port":8080},
         "display":{"photoFit":"crop"}}
        """#))
        XCTAssertEqual(settings, FrameSettings(name: "Hall", intervalMinutes: 5, quietHours: ["23:00-07:00"],
                                               extraHosts: ["10.0.0.9"], photoFit: "crop"))
        XCTAssertEqual(FrameSettings([:]), FrameSettings(quietHours: [], extraHosts: []))
    }

    func testTheSchedule() throws {
        let schedule = try read(Schedule.self, #"""
        {"parts":[{"id":"p1","name":"Evening","from":"18:00","to":"23:00","enabled":true,"playlist":"Calm night"},7,
                  {"id":"p2","enabled":"often"}],"active":"p1","maxParts":4}
        """#)
        XCTAssertEqual(schedule.parts, [
            Schedule.Part(id: "p1", name: "Evening", from: "18:00", to: "23:00", enabled: true, playlist: "Calm night"),
            Schedule.Part(id: "p2")
        ])
    }

    func testAClip() throws {
        let answer = try read(ClipAnswer.self, #"""
        {"key":"a","moves":true,"clip":{"url":"/clip.webp?key=a&v=1","ms":4000,"loops":3,"mask":"data:image/png;base64,AA==","pixel":true,"box":[0,0.1,1,0.8]}}
        """#)
        XCTAssertEqual(answer.clip?.box, [0, 0.1, 1, 0.8])
        XCTAssertEqual(answer.clip?.loops, 3)
        XCTAssertEqual(answer.clip?.mask, "data:image/png;base64,AA==")
        let still = try read(ClipAnswer.self, #"{"key":"a","moves":true,"clip":null,"again":5}"#)
        XCTAssertNil(still.clip)
        XCTAssertEqual(still.again, 5)
    }
}
