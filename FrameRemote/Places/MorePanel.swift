import SwiftUI

/// What is set once and then left alone.
struct MorePanel: View {
    let store: FrameStore
    @Environment(AppModel.self) private var model

    var body: some View {
        let has = FrameHas(store.state), night = NightWork.of(store), reading = night.reading(store)
        VStack(alignment: .leading, spacing: 0) {
            if let isOn = has.isAutomatic {
                FrameSwitch("Automatic brightness", id: "frame.automatic", isOn: isOn) { isOn in
                    store.setAutomatic(isOn)
                    return store.isWaiting(.automatic)
                }
                .pale(store.link)
            }
            if let reading { nights(reading, night).padding(.top, 4).padding(.bottom, 8) }
            FrameLink(title: Place.connection.title) { model.open(.connection) }.accessibilityIdentifier("frame.connection")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .asksBeforeLight(store, night)
        // The second half of a double tap on "More settings".
        .deaf(after: 0, isNew: true)
    }

    @ViewBuilder private func nights(_ reading: NightHours.Reading, _ night: NightWork) -> some View {
        if reading == .byHand {
            FrameFact(title: NightWork.name, value: "Set by hand on the website").accessibilityIdentifier("night.byHand")
        } else {
            let hours = night.hours(store), isOff = reading == .off
            VStack(alignment: .leading, spacing: 8) {
                Text("Off on these nights")
                    .font(Styles.second.weight(.semibold))
                    .foregroundStyle(Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                PieceChips {
                    ForEach(NightHours.Nights.allCases, id: \.self) { nights in
                        FrameChip(title: nights.title, isOn: nights == hours.nights) {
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
