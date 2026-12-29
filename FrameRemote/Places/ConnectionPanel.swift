import SwiftUI
import UIKit

/// Which frame this is, and how the phone reaches it.
struct ConnectionPanel: View {
    let store: FrameStore
    @State private var isAsking = false
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(ConnectionWords.ways(store.record, store.link, store.address, store.roundTrip)) { way in
                FrameFact(title: way.title, value: way.answer, second: way.address).accessibilityIdentifier("connection.\(way.title)")
            }
            pin
            ForEach(model.others) { frame in
                FrameLink(title: "Switch to “\(frame.name)”", value: frame.home.text) { model.use(frame, pin: nil, looksForPack: true) }
                    .accessibilityIdentifier("connection.switch")
            }
            FrameLink(title: "Add another frame") { model.sheet = .findAnother }.accessibilityIdentifier("connection.add")
            Button { isAsking = true } label: {
                Text(ConnectionPanel.forgetTitle)
                    .font(Styles.button)
                    .foregroundStyle(Colors.ink)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .accessibilityIdentifier("connection.forget")
            .confirmationDialog("Forget “\(store.record.name)”?", isPresented: $isAsking, titleVisibility: .visible) {
                Button(ConnectionPanel.forgetTitle, role: .destructive) { forget() }
            } message: {
                Text("This \(ConnectionPanel.device) forgets how to reach it, and its PIN. The frame itself stays as it is.")
            }
            about
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The second half of a double tap on "Connection".
        .deaf(after: 0, isNew: true)
    }

    private static let forgetTitle = "Forget this frame"
    private static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    @ViewBuilder private var pin: some View {
        if store.link == .pinNeeded {
            FrameLink(title: "PIN", value: "Needed") { model.sheet = .pin }.accessibilityIdentifier("connection.pin")
        } else if let isSet = store.state?.app?.pinSet {
            FrameFact(title: "PIN", value: isSet ? "Set" : "None", second: isSet ? nil : "You can set one on the frame’s website.",
                      website: isSet ? nil : ConnectionWords.website(store.record, store.address))
                .accessibilityIdentifier("connection.pin")
        }
    }

    /// The app brings no picture along, not one: a piece's credit is the frame's to give.
    private var about: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ConnectionWords.version(Bundle.main.infoDictionary)).accessibilityIdentifier("about.version")
            Text("Open source, under the MIT license.")
            Text("The pictures come from your frame. The app brings none of its own.")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Colors.faint)
        .padding(.top, 14)
    }

    private func forget() {
        let id = store.record.id
        NightWork.of(store).forget(id)
        model.forget(id)
    }
}
