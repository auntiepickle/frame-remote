import SwiftUI

/// What is set once and then left alone.
struct MorePanel: View {
    let store: FrameStore
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let night = NightWork.of(store), reading = night.reading(store)
        VStack(alignment: .leading, spacing: 0) {
            if let reading { nights(reading, night).padding(.top, 4).padding(.bottom, 8) }
            FrameLink(title: Place.connection.title) { model.open(.connection) }.accessibilityIdentifier("frame.connection")
            FrameLink(title: "More on the website", symbol: Symbols.website) { openURL(website) }.accessibilityIdentifier("frame.website")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .asksBeforeLight(store, night)
        // The second half of a double tap on "More settings".
        .deaf(after: 0, isNew: true)
    }

    private var website: URL { ConnectionWords.website(store.record, store.address) }

    @ViewBuilder private func nights(_ reading: NightHours.Reading, _ night: NightWork) -> some View {
        if reading == .byHand {
            FrameFact(title: NightWork.name, value: "Set by hand on the website", website: website).accessibilityIdentifier("night.byHand")
        } else {
            let hours = night.hours(store), isOff = reading == .off
            VStack(alignment: .leading, spacing: 8) {
                Text("Off on these nights")
                    .font(Styles.second.weight(.semibold))
                    .foregroundStyle(Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                PieceChips {
                    ForEach(NightHours.Nights.allCases, id: \.self) { nights in
                        FrameChip(title: nights.title, isOn: nights == hours.nights, lines: letters.isAccessibilitySize ? 2 : 1) {
                            var new = hours
                            new.nights = nights
                            night.set(new, store)
                        }
                        .accessibilityIdentifier("night.\(nights.title)")
                    }
                }
                // While it does not go dark at all, there is nothing to choose.
                .disabled(isOff)
                .pale(isOff ? .fresh : store.link)
            }
        }
    }
}
