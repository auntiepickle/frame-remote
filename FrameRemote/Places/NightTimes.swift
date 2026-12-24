import SwiftUI

/// "From 11:00 PM to 7:00 AM": each of the two opens iOS's own wheels, and is sent when those are closed. While it was being turned, the
/// frame would go dark at every hour that passes by.
struct NightTimes: View {
    let hours: NightHours
    let set: (NightHours) -> Void
    @State private var open: End?
    @State private var chosen = 0
    @Environment(\.dynamicTypeSize) private var letters

    private enum End { case from, to }

    var body: some View {
        let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            end(.from, "From")
            end(.to, "to")
        }
        .frame(minHeight: 48)
    }

    private func end(_ end: End, _ word: String) -> some View {
        let minute = open == end ? chosen : end == .from ? hours.from : hours.to
        return HStack(spacing: 8) {
            Text(word).font(Styles.second).foregroundStyle(Colors.faint).accessibilityHidden(true)
            FrameChip(title: NightClock.text(minute)) {
                chosen = minute
                open = end
            }
            .accessibilityLabel("\(end == .from ? "Goes dark at" : "Comes on again at") \(NightClock.text(minute))")
            .accessibilityIdentifier(end == .from ? "night.from" : "night.to")
            .popover(isPresented: Binding(get: { open == end }, set: { if !$0 { close(end) } })) {
                DatePicker(word, selection: Binding(get: { NightClock.date(chosen) }, set: { chosen = NightClock.minute($0) }),
                           displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .padding(.horizontal, 12)
                    // Not a sheet, which would cover the picture.
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func close(_ end: End) {
        guard open == end else { return }
        open = nil
        var new = hours
        if end == .from { new.from = chosen } else { new.to = chosen }
        if new != hours { set(new) }
    }
}

/// A minute of the day as iOS shows and asks for it. The frame's clock is meant, whatever the phone's zone is: only hours and minutes
/// count, on a day on which no clock was changed.
enum NightClock {
    /// Made anew each time: the phone may have gone to another zone.
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static func date(_ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: minute / 60, minute: minute % 60)) ?? Date()
    }

    static func minute(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func text(_ minute: Int) -> String { date(minute).formatted(date: .omitted, time: .shortened) }
}

extension View {
    /// On the panels that can change the dark hours. Nothing turns the frame's screen on without saying so.
    func asksBeforeLight(_ store: FrameStore, _ night: NightWork) -> some View {
        confirmationDialog("This turns the frame's screen on.",
                           isPresented: Binding(get: { night.question != nil }, set: { if !$0 { night.question = nil } }),
                           titleVisibility: .visible, presenting: night.question) { rules in
            Button("Turn on and save") { night.agree(rules, store) }
        } message: { _ in
            Text("It is off now. When its dark hours change, the frame goes by them at once.")
        }
        // The PIN was asked for, and was right.
        .onChange(of: store.link) { if store.link == .fresh { night.goOn(store) } }
    }
}
