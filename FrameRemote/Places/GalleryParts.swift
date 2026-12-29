import SwiftUI

// What the pages of the Collection are made of.

extension View {
    /// For every button that would change something, while the frame does not answer. It can still be pressed: the store says what was not
    /// sent.
    func pale(_ link: LinkState) -> some View { opacity(link.isLost ? 0.45 : 1) }

    /// Deaf for a moment after each tap that puts another button in this place: the second half of a double tap would press that one.
    /// `taps` counts them. `isNew`: the tap before has opened this very view.
    func deaf(after taps: Int, isNew: Bool = false) -> some View { modifier(Deaf(taps: taps, isNew: isNew)) }
}

private struct Deaf: ViewModifier {
    let taps: Int
    @State private var heard: Int
    /// How often it has been deaf, and is no more. For the tests, which are too slow to see it.
    @State private var times = 0

    init(taps: Int, isNew: Bool) {
        self.taps = taps
        _heard = State(initialValue: isNew ? taps - 1 : taps)
    }

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(taps == heard)
            // Nor may the tap go through to what lies behind.
            .overlay {
                if taps != heard {
                    Color.clear.contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                }
            }
            #if DEBUG
            .overlay(alignment: .topLeading) {
                if TestArguments().countsEmpty { TestMark(id: "test.deaf", text: taps == heard ? "hears \(times)" : "deaf") }
            }
            #endif
            .task(id: taps) {
                guard taps != heard else { return }
                // Also when iOS ends this early: one that is not waited for any more must not stay deaf for ever.
                try? await Task.sleep(for: .milliseconds(700))
                heard = taps
                times += 1
            }
    }
}

/// Over a picture, so that white words can be read on it.
struct GalleryShade: View {
    /// The words reach up to its upper edge.
    var isWhole = false

    static let tone = Color(red: 12 / 255, green: 10 / 255, blue: 8 / 255)
    private static let stops: [Gradient.Stop] = [
        .init(color: tone.opacity(0.78), location: 0), .init(color: tone.opacity(0.7), location: 0.26),
        .init(color: tone.opacity(0.46), location: 0.44), .init(color: tone.opacity(0.18), location: 0.6),
        .init(color: tone.opacity(0), location: 0.76)
    ]

    var body: some View {
        ZStack {
            LinearGradient(stops: GalleryShade.stops, startPoint: .bottom, endPoint: .top)
            if isWhole { GalleryShade.tone.opacity(0.6) }
        }
        .allowsHitTesting(false)
    }
}

/// The dot and "On the wall".
struct GalleryMark: View {
    var hasMenu = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Colors.accent).frame(width: 8, height: 8)
            Text(Words.hanging).lineLimit(1).minimumScaleFactor(0.7)
            if hasMenu { Image(systemName: Symbols.menu).font(Styles.small).padding(.leading, -2) }
        }
        .foregroundStyle(Colors.ink)
    }
}

/// A button without glass: it stands on glass, on a picture or on the ground.
struct GalleryButton: View {
    let title: String
    var isWhite = false
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(title)
                .font(Styles.second.weight(.semibold))
                .foregroundStyle(isWhite ? Colors.onInk : Colors.ink)
                .lineLimit(1)
                .padding(.horizontal, 17)
                .frame(minWidth: 44, minHeight: 44)
                .background(isWhite ? Colors.on : Colors.fill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(Pressed())
    }
}

/// Hang, or that it hangs, with the menu for that.
struct GalleryHang: View {
    let store: FrameStore
    let name: String
    let choice: CollectionWall.Choice
    @State private var taps = 0
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        // At the right of a name, or with the largest letters below it.
        ZStack(alignment: letters.isAccessibilitySize ? .leading : .trailing) {
            // The wider of the two keeps its room, and so the name beside it never moves.
            mark.hidden().accessibilityHidden(true)
            switch choice {
            case .hang:
                GalleryButton(title: Words.hang, isWhite: true) {
                    taps += 1
                    store.hang(only: name)
                }
                .pale(store.link)
                .accessibilityLabel("\(Words.hang) \(name)")
                .accessibilityIdentifier("gallery.\(name).hang")
            case .hangs:
                Menu {
                    GalleryMenu(store: store, name: name, choice: choice)
                } label: {
                    mark
                }
                .menuStyle(.button)
                .buttonStyle(Pressed())
                .accessibilityLabel("\(name), \(Words.hanging)")
                .accessibilityIdentifier("gallery.\(name).wall")
            case .nothing:
                EmptyView()
            }
        }
        .animation(Motion.words(isReduced), value: choice)
        .deaf(after: taps)
    }

    private var mark: some View {
        GalleryMark(hasMenu: true)
            .font(Styles.second.weight(.semibold))
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}

/// What can be done with a gallery, as the entries of a menu.
struct GalleryMenu: View {
    let store: FrameStore
    let name: String
    let choice: CollectionWall.Choice

    var body: some View {
        switch choice {
        case .hang(let canJoin):
            Button(Words.hang) { store.hang(only: name) }
            if canJoin { Button("Hang as well") { store.hang(asWell: name) } }
        case .hangs(let canLeave):
            if canLeave { Button(Words.takeOff) { store.takeOff(name) } }
            Button("Hang everything") { store.hangEverything() }
        case .nothing:
            EmptyView()
        }
    }
}
