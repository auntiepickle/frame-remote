import SwiftUI

/// Title, artist and the line of time, as on a museum's label. Its height is given; what does not fit becomes smaller, never higher.
struct WallLabel: View {
    let piece: WallPiece?
    let line: WallLine?
    let isTight: Bool
    /// The title leads to what else there is about the piece. nil: nothing now.
    let open: (() -> Void)?
    let act: (WallLine.Act) -> Void
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // One name fades into the other in the same place.
            ZStack(alignment: .topLeading) {
                if let piece {
                    Button { open?() } label: { name(piece).contentShape(.rect) }
                        .buttonStyle(Pressed())
                        .allowsHitTesting(open != nil)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHint(open == nil ? "" : "Shows more about it")
                        .accessibilityIdentifier("wall.title")
                        .id(piece.key)
                        .transition(.opacity)
                }
            }
            if let line {
                TimeLine(line: line, isTight: isTight, act: act).padding(.top, isTight ? -8 : 0)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.words(isReduced), value: piece)
        .animation(Motion.words(isReduced), value: line)
    }

    private func name(_ piece: WallPiece) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(piece.title)
                .font(Styles.title)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.leading)
            if !piece.second.isEmpty {
                HStack(spacing: 6) {
                    Text(piece.second).font(Styles.second).lineLimit(1)
                    if open != nil { Image(systemName: Symbols.next).font(Styles.small).accessibilityHidden(true) }
                }
                .foregroundStyle(Colors.faint)
            }
        }
        // Its lines go before everything else, also where a point is missing.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What else there is about the piece, where it has room beside the picture.
struct WallDetails: View {
    let store: FrameStore
    let piece: WallPiece
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        ScrollView {
            ZStack(alignment: .topLeading) {
                PieceDetails(store: store, piece: piece).padding(.bottom, 16).id(piece.key).transition(.opacity)
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        // Words that go on below are seen to do so.
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            }
        }
        .animation(Motion.words(isReduced), value: piece.key)
    }
}

/// One thing is said, with at most one button.
struct TimeLine: View {
    let line: WallLine
    let isTight: Bool
    let act: (WallLine.Act) -> Void

    var body: some View {
        HStack(spacing: 8) {
            LineMark(mark: line.mark)
            Text(line.text)
                .font(Styles.running)
                .foregroundStyle(line.mark == .arrived ? Colors.ink : Colors.faint)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("wall.line")
            Spacer(minLength: 0)
            if let button = line.button, let action = line.act {
                Button { act(action) } label: {
                    Text(button)
                        .font(Styles.second.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(minHeight: isTight ? 36 : 44)
                        .background(Colors.fill, in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(Pressed())
                .fixedSize()
                .accessibilityLabel(line.spoken ?? button)
                .accessibilityIdentifier("notice.button")
            }
        }
        .frame(minHeight: 44)
    }
}

/// Before the words: a small wait, the dot for what has just been hung, or the broken link.
struct LineMark: View {
    let mark: WallLine.Mark

    var body: some View {
        switch mark {
        case .none:
            EmptyView()
        case .wait:
            ProgressView().controlSize(.small).tint(Colors.ink).accessibilityHidden(true)
        case .arrived:
            Circle().fill(Colors.accent).frame(width: 8, height: 8).accessibilityHidden(true)
        case .lost:
            Image(systemName: Symbols.silent).font(Styles.second).accessibilityHidden(true)
        }
    }
}

/// At rest there is no label: what has to be said all the same stands on a piece of glass above the row.
struct WallCapsule: View {
    let line: WallLine
    let text: String
    let act: (WallLine.Act) -> Void

    var body: some View {
        HStack(spacing: 10) {
            LineMark(mark: line.mark)
            Text(text)
                .font(Styles.second.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("wall.line")
            if let button = line.button, let action = line.act {
                Button { act(action) } label: {
                    Text(button)
                        .font(Styles.second.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.2), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(Pressed())
                .accessibilityLabel(line.spoken ?? button)
                .accessibilityIdentifier("notice.button")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, line.button == nil ? 18 : 4)
        .frame(height: 52)
        .onGlass(.capsule, isTouched: line.button != nil)
        // It grows with the letters as far as it has room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Below a picture that is whole at rest: what it is, and for how long.
struct SmallLine: View {
    let title: String
    let time: String

    var body: some View {
        HStack(spacing: 0) {
            Text(title).fontWeight(.semibold).foregroundStyle(Colors.ink).lineLimit(1).truncationMode(.tail)
            if !time.isEmpty {
                Text(" · " + time).monospacedDigit().foregroundStyle(Colors.faint).lineLimit(1).layoutPriority(1)
            }
        }
        .font(Styles.second)
        .minimumScaleFactor(0.85)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wall.small")
    }
}
