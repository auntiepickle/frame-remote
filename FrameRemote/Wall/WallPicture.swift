import SwiftUI

/// The picture on the wall. It is one view at rest and touched, so that it travels when its place changes.
struct WallPicture: View {
    let image: WallImage?
    /// The piece whose clip plays over it; nil: none.
    var moving: PieceKey? = nil
    let isOff: Bool
    /// The frame does not answer: what is seen is the last picture, and it says so by its color.
    let isLost: Bool
    /// Something else is held in front.
    let isBehind: Bool
    /// It does not fill the window, so it has an edge and a shadow.
    let isFree: Bool
    /// Nothing is here yet, and something is being waited for.
    let isAwaited: Bool
    /// Mostly the phone has a picture at once, and then no empty block is to flash up before it.
    @State private var isLate = false
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    Colors.solid.opacity(isLate ? 1 : 0)
                    if image == nil, isAwaited, isLate { ProgressView().controlSize(.large).tint(Colors.faint) }
                    Fading(image: image).geometryGroup()
                    MovingPicture(key: moving, isOpened: true, isOverWall: true)
                }
            }
            .saturation(isLost ? 0.12 : isBehind ? 0.7 : 1)
            .colorMultiply(Color(white: (isLost ? 0.8 : 1) * (isBehind ? 0.36 : 1)))
            .overlay { Color.black.opacity(isOff ? 1 : 0) }
            .clipped()
            .overlay { Rectangle().strokeBorder(Color.white.opacity(isFree ? 0.16 : 0), lineWidth: 0.5) }
            .background { Rectangle().fill(Color.black).shadow(color: .black.opacity(isFree ? 0.5 : 0), radius: 30, y: 22) }
            .opacity(isLate || isOff || image != nil ? 1 : 0)
            .animation(Motion.words(isReduced), value: [isOff, isLost, isBehind])
            // Its place moves in its own time, whatever fades inside meanwhile.
            .geometryGroup()
            .contentShape(.rect)
            .accessibilityIgnoresInvertColors()
            .task {
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                withAnimation(Motion.words(isReduced)) { isLate = true }
            }
    }
}

/// Fills its place, and comes over the one before it. That one stays below until the new one is there, or the ground would shine through.
private struct Fading: View {
    let image: WallImage?
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        ZStack {
            ForEach(image.map { [$0] } ?? []) { one in
                Color.clear
                    .overlay { Image(uiImage: one.image).resizable().interpolation(.high).scaledToFill() }
                    .clipped()
                    .zIndex(Double(one.id))
                    .transition(AnyTransition.asymmetric(insertion: .opacity, removal: after))
            }
        }
        .animation(Motion.change(isReduced), value: image)
    }

    private var after: AnyTransition { .opacity.animation(.linear(duration: 0.05).delay(isReduced ? 0.2 : 0.55)) }
}

/// The picture's own light, over the whole window and darker towards its edges.
struct WallGround: View {
    let light: WallImage?
    let isOff: Bool
    let isLost: Bool
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        ZStack {
            Colors.ground
            ZStack {
                ForEach(light.map { [$0] } ?? []) { one in
                    // A little larger than the window, so that no rim of it is seen.
                    Image(uiImage: one.image).resizable().scaleEffect(1.12).transition(.opacity)
                }
            }
            .animation(Motion.change(isReduced), value: light)
            .saturation(isLost ? 0.1 : 1.25)
            .opacity(isOff ? 0.06 : 0.5)
            .animation(Motion.words(isReduced), value: [isOff, isLost])
            EllipticalGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.34), location: 0.6),
                                       .init(color: .black.opacity(0.62), location: 1)],
                               center: UnitPoint(x: 0.5, y: 0.36), startRadiusFraction: 0, endRadiusFraction: 0.75)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// What comes next, in front of the wall. Its place is given from outside, also the one that it grows into.
struct HeldPicture: View {
    let image: WallImage
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Fading(image: image)
            .overlay { MovingPicture(key: image.key, isOpened: true, isOverWall: image.isOfWall) }
            .geometryGroup()
            .clipShape(shape)
            .background { shape.fill(Color.black).shadow(color: .black.opacity(0.6), radius: 30, y: 18) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .accessibilityIgnoresInvertColors()
    }
}

/// Something is on its way, and nobody knows how long it takes: a short piece runs to and fro. With "Reduce Motion" it stands still.
struct RunningLine: View {
    @Environment(\.accessibilityReduceMotion) private var isReduced
    private static let share: CGFloat = 0.36
    private static let seconds = 1.4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: isReduced)) { moment in
            GeometryReader { place in
                Rectangle()
                    .fill(Colors.accent)
                    .frame(width: place.size.width * RunningLine.share)
                    .offset(x: place.size.width * (1 - RunningLine.share) * (isReduced ? 0.5 : RunningLine.way(moment.date)))
            }
        }
        .background(Color.white.opacity(0.22))
        .clipShape(.capsule)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 0 at the left, 1 at the right, slower at both ends.
    private static func way(_ date: Date) -> CGFloat {
        let part = date.timeIntervalSinceReferenceDate / seconds
        return CGFloat((1 - cos(part * .pi)) / 2)
    }
}

/// On the dark wall: the only button that matters now.
struct TurnOn: View {
    /// "Off until 7:00 AM", where nothing else says it.
    let reason: String?
    let isSmall: Bool
    let act: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            RoundButton("Turn on the frame’s screen", Symbols.power, size: isSmall ? 52 : 72, act: act)
                .accessibilityIdentifier("wall.turnOn")
            VStack(spacing: 8) {
                Text(Words.turnOn).font(Styles.button).accessibilityHidden(true)
                if let reason {
                    Text(reason).font(Styles.second).foregroundStyle(Colors.faint).multilineTextAlignment(.center)
                }
            }
            .dynamicTypeSize(...(isSmall ? DynamicTypeSize.xxLarge : .accessibility3))
        }
        .padding(8)
    }
}
