import XCTest
@testable import FrameRemote

final class KeychainTests: XCTestCase {
    func testAPinIsKeptReplacedAndForgotten() {
        let frame = UUID()
        defer { Keychain.remove(for: frame) }
        XCTAssertNil(Keychain.pin(for: frame))
        XCTAssertTrue(Keychain.save("1234", for: frame))
        XCTAssertTrue(Keychain.save("98765", for: frame))
        XCTAssertEqual(Keychain.pin(for: frame), "98765")
        Keychain.remove(for: frame)
        XCTAssertNil(Keychain.pin(for: frame))
    }
}
