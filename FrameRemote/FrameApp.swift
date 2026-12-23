import SwiftUI

@main
struct FrameApp: App {
    // AppModel will hold it. It is here from the first build on, because iOS wakes the app for uploads that are through.
    @State private var outbox = Outbox(makeAPI: { FrameClient(address: $0, pin: $1) })

    var body: some Scene {
        WindowGroup {
            first
        }
        // Also the share sheet's session, whose name begins with the same words.
        .backgroundTask(.urlSession(matching: { $0.hasPrefix(UploadRequest.appSession) })) { [outbox] sessionID in
            await outbox.finishEvents(for: sessionID)
        }
        .backgroundTask(.appRefresh(UploadRequest.look)) { [outbox] in
            await outbox.look()
        }
    }

    @ViewBuilder private var first: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-testPage") { TestPage() } else { ground }
        #else
        ground
        #endif
    }

    private var ground: some View {
        Color("Ground").ignoresSafeArea()       // until the first screen's package puts it here
    }
}
