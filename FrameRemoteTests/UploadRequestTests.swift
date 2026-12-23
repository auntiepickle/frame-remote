import XCTest
@testable import FrameRemote

final class UploadRequestTests: XCTestCase {
    private func makeItem(_ name: String = "a.jpg", bytes: Int = 10) -> Outgoing {
        Outgoing(frame: UUID(), name: name, album: "Photos, mine", bytes: bytes, putUp: .notNow, addedAt: Date())
    }

    func testTheRequest() {
        let item = makeItem()
        let request = UploadRequest.make(to: FrameAddress(host: "eo2.local"), pin: "1234", for: item)
        XCTAssertEqual(request.url?.absoluteString,
                       "http://eo2.local:8080/upload?album=Photos%2C%20mine&name=a.jpg&once=\(item.id.uuidString)")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-EO2-PIN"), "1234")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Requested-With"), "eo2")
    }

    func testWhatTheFrameWouldRefuseDoesNotSetOut() {
        XCTAssertNil(UploadRequest.objection(to: makeItem()))
        XCTAssertNil(UploadRequest.objection(to: makeItem("a.MP4", bytes: 200 * 1024 * 1024)))
        XCTAssertNotNil(UploadRequest.objection(to: makeItem(bytes: 200 * 1024 * 1024 + 1)))
        XCTAssertNotNil(UploadRequest.objection(to: makeItem(bytes: 0)))
        XCTAssertNotNil(UploadRequest.objection(to: makeItem("a.heic")))
        XCTAssertNotNil(UploadRequest.objection(to: makeItem("jpg.txt")))
    }

    func testTheSessions() {
        XCTAssertNotEqual(UploadRequest.appSession, UploadRequest.shareSession)
        XCTAssertTrue(UploadRequest.shareSession.hasPrefix(UploadRequest.appSession))
        let settings = UploadRequest.configuration("test.outbox")
        XCTAssertEqual(settings.identifier, "test.outbox")
        XCTAssertEqual(settings.httpMaximumConnectionsPerHost, 1)
        XCTAssertTrue(settings.sessionSendsLaunchEvents)
        XCTAssertEqual(settings.timeoutIntervalForResource, 3600)
    }

    /// Under another name iOS refuses to look, and says nothing that anybody would see.
    func testTheLookIsAllowed() {
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        XCTAssertEqual(allowed, [UploadRequest.look])
    }

    func testNamesAreFitForTheFrame() {
        let name = Outgoing.name(for: URL(filePath: "/tmp/My Photo.JPG"))
        XCTAssertNotNil(name.wholeMatch(of: #/photo-\d{8}-\d{6}-[0-9a-f]{8}\.jpg/#), name)
    }
}
