import SwiftUI

/// The frame itself: its screen, how bright it is, and when it goes dark. What this frame does not have is not there.
struct FramePanel: View {
    let store: FrameStore
    @Environment(AppModel.self) private var model

    var body: some View {
        let has = FrameHas(store.state), night = NightWork.of(store), reading = night.reading(store)
        VStack(alignment: .leading, spacing: 0) {
            if store.state == nil, store.link == .asking { GalleryNote(kind: .waiting(isAsking: true)) {} }
            if let isOn = has.isScreenOn {
                FrameSwitch("Screen", id: "frame.screen", isOn: isOn) { isOn in
                    store.setScreen(isOn)
                    return store.isWaiting(.screen)
                }
                .pale(store.link)
            }
            if let level = has.brightness {
                FrameBrightness(level: level, isAutomatic: has.isAutomatic == true,
                                automatic: has.isAutomatic == nil ? nil : { store.setAutomatic(true) }) { store.setBrightness($0) }
                    .pale(store.link)
                    .padding(.top, 2)
            }
            if let reading { dark(reading, night) }
            FrameLink(title: "More settings") { model.open(.more) }.accessibilityIdentifier("frame.more")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .asksBeforeLight(store, night)
    }

    @ViewBuilder private func dark(_ reading: NightHours.Reading, _ night: NightWork) -> some View {
        if reading == .byHand {
            FrameFact(title: NightWork.name, value: "Set by hand on the website",
                      website: ConnectionWords.website(store.record, store.address))
                .accessibilityIdentifier("night.byHand")
        } else {
            let isOff = reading == .off
            FrameSwitch(NightWork.name, id: "night.switch", isOn: !isOff) { night.turn($0, store) }.pale(store.link)
            // They keep their place while they do not count, and say what a tap on the switch would bring back.
            NightTimes(store: store, night: night)
                .disabled(isOff)
                .pale(isOff ? .fresh : store.link)
        }
    }
}
