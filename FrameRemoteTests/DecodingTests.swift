import XCTest
@testable import FrameRemote

final class DecodingTests: XCTestCase {
    private struct Sample: Codable, Equatable {
        @Soft var word: String? = nil
        @Soft var count: Int? = nil
        @SoftList var words: [String]? = nil
    }

    private func read<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    func testMissingNullAndOddValuesAreNil() throws {
        XCTAssertEqual(try read(Sample.self, "{}"), Sample())
        XCTAssertEqual(try read(Sample.self, #"{"word":null,"count":null,"words":null}"#), Sample())
        XCTAssertEqual(try read(Sample.self, #"{"word":5,"count":"x","words":"y","new":[1]}"#), Sample())
        XCTAssertEqual(try read(Sample.self, #"{"word":"a","count":"x","words":["b",3,null,"c"]}"#),
                       Sample(word: "a", count: nil, words: ["b", "c"]))
    }

    func testNilIsNotWritten() throws {
        let data = try JSONEncoder().encode(Sample(word: "a", count: nil, words: nil))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"word":"a"}"#)
        XCTAssertEqual(try JSONDecoder().decode(Sample.self, from: data), Sample(word: "a", count: nil, words: nil))
    }

    func testAListLosesOnlyItsOddEntries() throws {
        XCTAssertEqual(try read(Lossy<Int>.self, #"[1,"x",null,{"a":1},[2],3]"#).items, [1, 3])
        XCTAssertThrowsError(try read(Lossy<Int>.self, #"{"a":1}"#))
    }

    func testAnyJSONGoesThereAndBack() throws {
        let json = #"{"a":[1,2.5,true,null,"x"],"b":{"c":false}}"#
        let value = try read(JSONValue.self, json)
        XCTAssertEqual(value.asFields?["a"]?.asList, [.number(1), .number(2.5), .bool(true), .null, .string("x")])
        XCTAssertEqual(value.asFields?["b"]?.asFields?["c"]?.asBool, false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(value), as: UTF8.self), json)
    }
}
