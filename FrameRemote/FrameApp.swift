import SwiftUI

@main
struct FrameApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            first
        }
        .onChange(of: phase, initial: true) {
            // Not for `inactive`: a call or the control center covers the app for a moment only.
            if phase == .active { model.start() } else if phase == .background { model.stop() }
        }
        // Also the share sheet's session, whose name begins with the same words.
        .backgroundTask(.urlSession(matching: { $0.hasPrefix(UploadRequest.appSession) })) { [model] sessionID in
            await model.outbox.finishEvents(for: sessionID)
        }
        .backgroundTask(.appRefresh(UploadRequest.look)) { [model] in
            await model.outbox.look()
        }
    }

    @ViewBuilder private var first: some View {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        Group {
            if arguments.contains("-testPage") { TestPage() } else if arguments.contains("-testBoxes") { Boxes() } else { ground }
        }
        .inTestWindow()
        #else
        ground
        #endif
    }

    private var ground: some View {
        Color("Ground").ignoresSafeArea()       // until the first screen's package puts it here
    }
}
