import SwiftUI
import UIKit

/// One of the two times of the night, while its wheel is open.
struct NightChoice: Equatable {
    enum End { case from, to }

    var end: End
    var minute: Int

    func put(into hours: NightHours) -> NightHours {
        var new = hours
        if end == .from { new.from = minute } else { new.to = minute }
        return new
    }
}

/// "From 11:00 PM to 7:00 AM": each of the two opens iOS's own wheels below the row, and is sent when those are closed.
struct NightTimes: View {
    let store: FrameStore
    let night: NightWork
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.isEnabled) private var isEnabled

    /// How much the panel's list grows while a wheel is open.
    static let wheelHeight: CGFloat = 160

    var body: some View {
        let hours = night.hours(store)
        let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                end(.from, "From", hours.from)
                end(.to, "to", hours.to)
            }
            .frame(minHeight: 48)
            if isEnabled, let choice = night.choice { wheel(choice) }
        }
        // Whoever leaves the panel has chosen.
        .onDisappear { night.endChoice(store) }
    }

    private func end(_ end: NightChoice.End, _ word: String, _ minute: Int) -> some View {
        let chosen = night.minute(of: end), text = NightClock.text(chosen ?? minute)
        return HStack(spacing: 8) {
            Text(word).font(Styles.second).foregroundStyle(Colors.faint).accessibilityHidden(true)
            FrameChip(title: text, isOn: chosen != nil) { night.choose(end, store) }
                .accessibilityLabel("\(NightTimes.spoken(end)) \(text)")
                .accessibilityIdentifier(end == .from ? "night.from" : "night.to")
        }
    }

    private static func spoken(_ end: NightChoice.End) -> String { end == .from ? "Goes dark at" : "Comes on again at" }

    private func wheel(_ choice: NightChoice) -> some View {
        DatePicker(NightTimes.spoken(choice.end),
                   selection: Binding(get: { NightClock.date(night.minute(of: choice.end) ?? choice.minute) },
                                      set: { night.turnWheel(choice.end, to: NightClock.minute($0)) }),
                   displayedComponents: .hourAndMinute)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .frame(height: NightTimes.wheelHeight)
            .clipped()
            .contentShape(.rect)
            .background { ComesInSight() }
            // A new one for the other time: a wheel that still turns would go on in there.
            .id(choice.end)
            .transition(AnyTransition.opacity.animation(Motion.words(isReduced)))
    }
}

/// Behind something that has just appeared in a list: the list goes so far that all of it can be seen. SwiftUI lets only the one who made
/// the list do that, and this one is the panel's.
private struct ComesInSight: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            Task { [weak self] in
                // The list has to know first how long it is now.
                try? await Task.sleep(for: .milliseconds(100))
                self?.show()
            }
        }

        private func show() {
            var above = superview
            while let view = above, !(view is UIScrollView) { above = view.superview }
            guard let list = above as? UIScrollView else { return }
            list.scrollRectToVisible(convert(bounds, to: list), animated: !UIAccessibility.isReduceMotionEnabled)
        }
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
        confirmationDialog("This turns the frame’s screen on.",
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
