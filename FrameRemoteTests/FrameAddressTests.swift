import XCTest
@testable import FrameRemote

final class FrameAddressTests: XCTestCase {
    func testWhatAPersonTypes() {
        let expected: [(typed: String, host: String, port: Int)] = [
            ("eo2.local", "eo2.local", 8080),
            ("  EO2.local \n", "eo2.local", 8080),
            ("eo2-1a2b", "eo2-1a2b.local", 8080),
            ("eo2.local.", "eo2.local", 8080),
            ("http://eo2-1a2b.local:8080/app?tab=1#top", "eo2-1a2b.local", 8080),
            ("eo2.local:8090", "eo2.local", 8090),
            ("eo2.local:80", "eo2.local", 8080),
            ("localhost:9000", "localhost", 9000),
            ("192.168.0.20", "192.168.0.20", 8080),
            ("10.0.0.9:8081", "10.0.0.9", 8081),
            ("100.64.0.1", "100.64.0.1", 8080),
            ("172.31.255.1", "172.31.255.1", 8080)
        ]
        for one in expected {
            XCTAssertEqual(FrameAddress(typed: one.typed), FrameAddress(host: one.host, port: one.port), one.typed)
        }
    }

    func testWhatIsRefused() {
        let wrong = [
            "", " ", "http://", "https://eo2.local", "ftp://eo2.local", "eo2.local:", "eo2.local:0", "eo2.local:99999",
            "eo2.local:80a", "eo2..local", "-eo2.local", "my frame", "name@eo2.local", "frame.example.org", "fr\u{E4}me",
            "[::1]", "192.0.2.1", "172.32.0.1", "100.128.0.1", "192.168.1", "192.168.1.256", "192.168..1", "20"
        ]
        for typed in wrong {
            XCTAssertNil(FrameAddress(typed: typed), typed)
        }
    }

    func testTextLeavesOutTheUsualPort() {
        XCTAssertEqual(FrameAddress(host: "eo2.local").text, "eo2.local")
        XCTAssertEqual(FrameAddress(host: "eo2.local", port: 8090).text, "eo2.local:8090")
    }

    func testEveryValueIsEncoded() {
        let address = FrameAddress(host: "eo2.local")
        XCTAssertEqual(address.url("/state").absoluteString, "http://eo2.local:8080/state")
        XCTAssertEqual(address.url("/filter", [("target", "Gr\u{FC}n + Blau, a|b&c=d"), ("id", "")]).absoluteString,
                       "http://eo2.local:8080/filter?target=Gr%C3%BCn%20%2B%20Blau%2C%20a%7Cb%26c%3Dd&id=")
    }

    func testAPathFromTheFrameKeepsItsQuery() {
        let url = FrameAddress(host: "eo2.local").url("/thumb?key=a%2Fb.png&t=7", [("s", "160")])
        XCTAssertEqual(url.absoluteString, "http://eo2.local:8080/thumb?key=a%2Fb.png&t=7&s=160")
    }

    func testAPathCannotNameAnotherHost() {
        let address = FrameAddress(host: "eo2.local")
        XCTAssertEqual(address.url("@192.0.2.1/x").host(), "eo2.local")
        XCTAssertEqual(address.url("//192.0.2.1/x").host(), "eo2.local")
    }
}
