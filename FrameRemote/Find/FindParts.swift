import SwiftUI

// What the way to a frame and the page for its PIN are made of. Nothing here floats over a picture, so nothing but the way back is glass.

/// The frame that is looked for: empty, with a light that runs over it, and at last with its picture.
struct FindSlot: View {
    let picture: CGImage?
    let isLooking: Bool
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        ZStack {
            shape.fill(Color.white.opacity(0.07))
            GeometryReader { place in
                Image(systemName: Symbols.frame)
                    .font(.system(size: place.size.width * 0.34))
                    .foregroundStyle(Color.white.opacity(0.2))
                    .frame(width: place.size.width, height: place.size.height)
            }
            .opacity(picture == nil ? 1 : 0)
            if isLooking, !isReduced { RunningLight() }
            if let picture {
                Color.clear
                    .overlay { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
                    .transition(.opacity)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5) }
        .background { shape.fill(Colors.ground).shadow(color: .black.opacity(0.45), radius: 30, y: 24) }
        .animation(Motion.change(isReduced), value: picture != nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIgnoresInvertColors()
    }
}

private struct RunningLight: View {
    private static let seconds = 1.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { moment in
            GeometryReader { place in
                LinearGradient(colors: [.clear, .white.opacity(0.1), .clear], startPoint: .leading, endPoint: .trailing)
                    .offset(x: place.size.width * RunningLight.way(moment.date))
            }
        }
    }

    /// From one width left of the frame to one width right of it.
    private static func way(_ date: Date) -> CGFloat {
        let part = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: seconds) / seconds
        return CGFloat(part * 2 - 1)
    }
}

/// Title, and below it points or one sentence.
struct FindText: View {
    let page: FindPage
    var hasPoints = true
    /// In a list everything has the height that it needs.
    var isTight = true

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(page.title)
                .font(Styles.page)
                .foregroundStyle(Colors.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("find.title")
            if hasPoints, !page.points.isEmpty { points }
            if !page.text.isEmpty { text }
        }
        .minimumScaleFactor(isTight ? 0.75 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(page.points, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Circle().fill(Color.white.opacity(0.6)).frame(width: 6, height: 6).padding(.leading, 2).offset(y: -4)
                    Text(point).font(Styles.row).foregroundStyle(Colors.ink.opacity(0.8))
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var text: some View {
        HStack(spacing: 9) {
            if page.isWaiting { LineMark(mark: .wait) }
            Text(page.text)
                // A number that runs leaves the words beside it where they are.
                .font(Styles.row.monospacedDigit())
                .foregroundStyle(Colors.ink.opacity(0.8))
                .accessibilityIdentifier("find.text")
        }
    }
}

/// The main button, or a quiet one.
struct FindButton: View {
    let title: String
    let isMain: Bool
    /// nil: as is usual for each of the two.
    var height: CGFloat? = nil
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(title)
                .font(Styles.button)
                .foregroundStyle(isMain ? Colors.onAccent : Colors.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: height ?? (isMain ? FindPlaces.main : FindPlaces.quiet))
                .background(isMain ? Colors.accent : Colors.fill, in: .rect(cornerRadius: 25))
                .contentShape(.rect(cornerRadius: 25))
        }
        .buttonStyle(Pressed())
    }
}

/// One line that reports: a wait, or what went wrong. Its place is there also while there is nothing to say.
struct FindLine: View {
    let text: String?
    let isWaiting: Bool

    var body: some View {
        HStack(spacing: 9) {
            if isWaiting { LineMark(mark: .wait) }
            if let text {
                Text(text)
                    .font(Styles.second.weight(.semibold))
                    .foregroundStyle(Colors.ink)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("find.line")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
