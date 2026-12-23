import XCTest

/// Info.plist lets the app speak plain http at home and nowhere else. Apple does not say how far one of its keys reaches, so
/// this asks iOS itself. The tests run inside the app, and so under the app's own Info.plist.
final class PlainHTTPTests: XCTestCase {
    func testAnAddressOutsideTheRangesIsRefused() async throws {
        // An address for documentation (RFC 5737): no machine has it. If iOS lets the request out, it runs into the time limit.
        let url = try XCTUnwrap(URL(string: "http://192.0.2.1:8080"))
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: settings)
        defer { session.invalidateAndCancel() }
        do {
            _ = try await session.data(from: url)
            XCTFail("Something answered at an address that nobody has")
        } catch {
            let error = error as NSError
            XCTAssertEqual(error.domain, NSURLErrorDomain)
            XCTAssertEqual(error.code, NSURLErrorAppTransportSecurityRequiresSecureConnection, "\(error)")
        }
    }
}
