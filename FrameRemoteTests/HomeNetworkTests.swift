import XCTest
@testable import FrameRemote

/// Which addresses are looked through. Nothing here asks a network.
final class HomeNetworkTests: XCTestCase {
    private func number(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> UInt32 { a << 24 | b << 16 | c << 8 | d }
    private func mask(_ bits: Int) -> UInt32 { bits == 0 ? 0 : ~UInt32(0) << UInt32(32 - bits) }
    private func hosts(_ own: UInt32, _ bits: Int) -> [String] { HomeNetwork.addresses(own, mask(bits)).map { $0.host } }

    func testAnOrdinaryNetwork() {
        let all = hosts(number(10, 0, 5, 40), 24)
        XCTAssertEqual(all.count, 253, "Without the network's own number, the one for everybody, and the phone")
        XCTAssertEqual(Array(all.prefix(4)), ["10.0.5.39", "10.0.5.41", "10.0.5.38", "10.0.5.42"], "The nearest first")
        for host in ["10.0.5.0", "10.0.5.255", "10.0.5.40", "10.0.4.1"] { XCTAssertFalse(all.contains(host), host) }
        XCTAssertTrue(HomeNetwork.addresses(number(10, 0, 5, 40), mask(24)).allSatisfy { $0.port == 8080 })
        XCTAssertEqual(Set(all).count, all.count)
    }

    func testATwiceAsLargeOne() {
        let all = hosts(number(10, 0, 5, 40), 23)
        XCTAssertEqual(all.count, 509)
        XCTAssertTrue(all.contains("10.0.4.1") && all.contains("10.0.5.254") && all.contains("10.0.4.255") && all.contains("10.0.5.0"))
        XCTAssertFalse(all.contains("10.0.4.0") || all.contains("10.0.5.255") || all.contains("10.0.6.1"))
    }

    /// Of a very large one only the part around the phone.
    func testALargeMask() {
        for bits in [8, 16, 21] {
            let all = hosts(number(10, 7, 9, 3), bits)
            XCTAssertLessThanOrEqual(all.count, 1024, "\(bits)")
            XCTAssertGreaterThan(all.count, 1000)
            XCTAssertTrue(all.contains("10.7.9.2") && all.contains("10.7.8.1") && all.contains("10.7.11.254"))
        }
        let first = hosts(number(10, 0, 0, 1), 8)
        XCTAssertFalse(first.contains("10.0.0.0"))
        let last = hosts(number(10, 255, 255, 254), 8)
        XCTAssertFalse(last.contains("10.255.255.255"))
    }

    /// As iOS lays them out. A mask may have no family, and end where only zeros follow.
    func testNumbersOutOfTheirBytes() {
        XCTAssertEqual(HomeNetwork.number([16, 2, 0, 0, 10, 0, 5, 40, 0, 0, 0, 0, 0, 0, 0, 0]), number(10, 0, 5, 40))
        XCTAssertEqual(HomeNetwork.number([16, 0, 0, 0, 255, 255, 254, 0, 0, 0, 0, 0, 0, 0, 0, 0]), mask(23))
        XCTAssertEqual(HomeNetwork.number([7, 0, 0, 0, 255, 255, 254]), mask(23))
        XCTAssertEqual(HomeNetwork.number([5, 0, 0, 0, 255]), mask(8))
        XCTAssertEqual(HomeNetwork.number([]), 0)
    }

    func testNetworksThatAreNotLookedThrough() {
        XCTAssertEqual(hosts(number(192, 0, 2, 5), 24), [], "Not a private one")
        XCTAssertEqual(hosts(number(100, 64, 0, 5), 24), [], "A VPN or a provider")
        XCTAssertEqual(hosts(number(172, 32, 0, 5), 24), [])
        XCTAssertEqual(hosts(number(169, 254, 0, 5), 16), [])
        XCTAssertEqual(hosts(number(10, 0, 0, 5), 32), [])
        XCTAssertEqual(hosts(number(10, 0, 0, 5), 31), [])
        XCTAssertEqual(hosts(number(10, 0, 0, 5), 0), [])
        XCTAssertEqual(HomeNetwork.addresses(number(10, 0, 0, 5), 0xFF00_FF00), [], "No mask")
        XCTAssertEqual(hosts(number(10, 0, 0, 5), 30), ["10.0.0.6"])
        XCTAssertFalse(hosts(number(172, 16, 0, 5), 24).isEmpty)
        XCTAssertFalse(hosts(number(172, 31, 0, 5), 24).isEmpty)
    }
}
