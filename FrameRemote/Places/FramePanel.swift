import SwiftUI

/// The frame itself: its screen, how bright it is, and when it goes dark. What this frame does not have is not there.
struct FramePanel: View {
    let store: FrameStore
    @Environment(AppModel.self) private var model

    var body: some View {
        let has = FrameHas(store.state), night = NightWork.of(store), reading = night.reading(store)
        VStack(alignment: .leading, spacing: 0) {
            if store.state == nil, store.link == .asking { GalleryNote(kind: .waiting(isAsking: true)) {} }
            if let sync = model.sync { FrameSyncRow(sync: sync) }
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

/// Brings the phone up to date, and says below its name what comes, or when that was the last time.
private struct FrameSyncRow: View {
    let sync: FrameSync
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        // "5 minutes ago" gets older while the panel is open.
        TimelineView(.periodic(from: .now, by: 30)) { moment in
            let line = SyncWords.line(sync.moment, at: sync.at, now: max(moment.date, sync.at ?? moment.date))
            Button { sync.start() } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Sync").font(Styles.button).foregroundStyle(Colors.ink)
                        Text(line)
                            .font(Styles.second.monospacedDigit())
                            .foregroundStyle(Colors.faint)
                            .multilineTextAlignment(.leading)
                            .id(line)
                            .transition(Motion.swap)
                    }
                    Spacer(minLength: 0)
                    ZStack {
                        if sync.isRunning {
                            ProgressView().controlSize(.small).tint(Colors.ink)
                        } else {
                            Image(systemName: Symbols.sync).font(Styles.button).foregroundStyle(Colors.ink)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(.rect)
                .animation(Motion.words(isReduced), value: line)
            }
            .buttonStyle(Pressed())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Sync")
            .accessibilityValue(line)
            .accessibilityAction { sync.start() }
            .accessibilityIdentifier("frame.sync")
        }
    }
}
