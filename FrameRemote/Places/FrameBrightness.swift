import SwiftUI

/// How bright the frame is: a key at each end, and between them a track of its own. The knob follows the finger, and the frame gets the
/// value when the finger lets go. For VoiceOver it is one thing, to be turned up and down.
struct FrameBrightness: View {
    let level: Int
    /// The frame goes by the light in the room, until somebody sets the brightness here.
    let isAutomatic: Bool
    /// Hands it back to that light. nil: the frame has no sensor.
    let automatic: (() -> Void)?
    let set: (Int) -> Void
    @State private var held: Held?
    /// iOS may take the finger away, for a call or a gesture of its own, and then says nothing but this.
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var isReduced

    private struct Held {
        var level: Int
        /// From the middle of the knob to the finger that has taken hold of it.
        let grip: CGFloat
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name
                    Spacer(minLength: 0)
                    reading(.trailing)
                }
                VStack(alignment: .leading, spacing: 4) {
                    name
                    reading(.leading)
                }
                VStack(alignment: .leading, spacing: 4) {
                    name
                    reading(.leading, isStacked: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                key(Symbols.dimmer, isUp: false)
                GeometryReader { place in track(place.size.width) }.frame(height: 44)
                key(Symbols.brighter, isUp: true)
            }
            .padding(.horizontal, -12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Brightness")
            .accessibilityValue(isAutomatic ? "Automatic, \(shown) percent" : "\(shown) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(isUp: true)
                case .decrement: step(isUp: false)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("frame.brightness")
        }
        .onChange(of: isHeld) { if !isHeld { held = nil } }
    }

    // What the track says for VoiceOver, it need not hear twice.
    private var name: some View {
        Text("Brightness").font(Styles.second.weight(.semibold)).foregroundStyle(Colors.ink).lineLimit(1).accessibilityHidden(true)
    }

    /// The value, and the chip beside or below it.
    private func reading(_ side: HorizontalAlignment, isStacked: Bool = false) -> some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: side, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return ZStack(alignment: Alignment(horizontal: side, vertical: .center)) {
            // All that can stand here keeps its room: the track must not move away below a finger.
            Group {
                value("Automatic")
                layout {
                    value("100%")
                    if automatic != nil { FrameChip(title: "Automatic") {} }
                }
            }
            .hidden()
            .accessibilityHidden(true)
            layout {
                value(isAutomatic && held == nil ? "Automatic" : "\(shown)%")
                chip
            }
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(Styles.running).foregroundStyle(Colors.faint).lineLimit(1).accessibilityHidden(true)
    }

    /// The way back, where the automatic was lost.
    @ViewBuilder private var chip: some View {
        if let automatic, !isAutomatic {
            FrameChip(title: "Automatic", act: automatic)
                .accessibilityLabel("Automatic brightness")
                .accessibilityIdentifier("frame.automatic")
        }
    }

    private var shown: Int { held?.level ?? level }

    /// At its end a key has nothing to do, unless it ends the automatic.
    private func leads(isUp: Bool) -> Bool { isAutomatic || FrameLevel.next(level, isUp: isUp) != level }

    private func step(isUp: Bool) {
        if leads(isUp: isUp) { set(FrameLevel.next(level, isUp: isUp)) }
    }

    private func key(_ symbol: String, isUp: Bool) -> some View {
        Button { step(isUp: isUp) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Colors.ink)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .disabled(!leads(isUp: isUp))
    }

    private func track(_ width: CGFloat) -> some View {
        let middle = FrameLevel.place(shown, in: width)
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.2)).frame(height: 6)
            Capsule().fill(isAutomatic && held == nil ? Color.white.opacity(0.5) : Colors.accent).frame(width: middle, height: 6)
            Capsule()
                .fill(Color.white)
                .frame(width: FrameLevel.knob.width, height: FrameLevel.knob.height)
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                .offset(x: middle - FrameLevel.knob.width / 2)
        }
        .frame(width: width, height: 44)
        .animation(held == nil ? Motion.words(isReduced) : nil, value: shown)
        .contentShape(.rect)
        // From the first touch on, so that the list below never gets this finger.
        .highPriorityGesture(drag(width, middle))
    }

    private func drag(_ width: CGFloat, _ middle: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { finger in
                let grip = held?.grip ?? FrameBrightness.grip(finger.startLocation.x, middle)
                held = Held(level: FrameLevel.at(finger.location.x - grip, in: width), grip: grip)
            }
            .onEnded { finger in
                let grip = held?.grip ?? FrameBrightness.grip(finger.startLocation.x, middle)
                let new = FrameLevel.at(finger.location.x - grip, in: width)
                held = nil
                // Touching the knob without moving it is no wish.
                if new != level || (isAutomatic && finger.translation.width != 0) { set(new) }
            }
    }

    /// On the knob it is taken where the finger lies; beside it, it comes to the finger.
    private static func grip(_ x: CGFloat, _ middle: CGFloat) -> CGFloat {
        abs(x - middle) <= 26 ? x - middle : 0
    }
}
