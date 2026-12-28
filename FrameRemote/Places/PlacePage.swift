import SwiftUI

/// A page over the picture: what stands on it comes from the files beside this one, and here are the way back, the way out, and the shade
/// that keeps the row readable over a list.
struct PlacePage: View {
    let store: FrameStore
    let place: Place
    let isWhole: Bool
    let width: CGFloat
    /// Kept free above, for the clock, and below, for the row.
    let top: CGFloat
    let foot: CGFloat
    /// A capsule stands above the row, and `foot` keeps its place free, too.
    let hasMessage: Bool
    /// No other page lies over it.
    let isFront: Bool
    /// Nothing lies below it but the wall.
    let isFirst: Bool
    /// On the Duo the round buttons stand in iOS's column.
    let hasButtons: Bool
    /// Without it the page cannot be closed: it has a place of its own beside the wall.
    let hasDone: Bool
    let band: CGFloat
    let back: () -> Void
    let done: () -> Void

    /// The title has gone up, and the list runs below the round buttons.
    @State private var isScrolled = false
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        // One place takes the turn of another on the same ground, as on a panel.
        ZStack(alignment: .topLeading) { content.id(place).transition(Motion.swap) }
            .onChange(of: place) { isScrolled = false }
            .environment(\.isPageScrolled, $isScrolled)
            // The page that is always open beside the wall is not one that has just come.
            .environment(\.isPageRead, isFront && (hasDone || !isFirst))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(PageTitle.space))
            .overlay(alignment: .top) { if isWhole { if beginsWithPicture { pictureShade } else { upperShade } } }
            .overlay(alignment: .bottom) { if isWhole { lowerShade } }
            .overlay(alignment: .top) { if hasButtons { buttons } }
            .background { if isWhole { Colors.ground } }
            .contentShape(.rect)
            .onEdgeSwipe(isEnabled: isWhole && !isFirst, back)
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape) { if !isFirst { back() } else if hasDone { done() } }
    }

    @ViewBuilder private var content: some View {
        switch place {
        case .collection: CollectionPage(store: store, room: room)
        case .gallery(let name): GalleryPage(store: store, room: room, name: name)
        case .storage: GalleryPage(store: store, room: room, name: nil)
        case .hanging: HangingPage(store: store, room: room)
        case .games: GamesPage(store: store, room: room)
        case .piece, .frame, .more, .connection: EmptyView()        // panels
        }
    }

    private var room: PlaceRoom {
        PlaceRoom(isWhole: isWhole, width: width, top: top, title: top + (isFirst || !hasButtons ? 6 : 60),
                  trailing: hasButtons && hasDone ? 60 : 0, foot: foot, band: band)
    }

    /// Its picture reaches up to the edge of the screen, behind the clock.
    private var beginsWithPicture: Bool {
        switch place {
        case .gallery, .storage: return true
        default: return false
        }
    }

    private var buttons: some View {
        // Without a container: they never touch, and it would be as wide as the page.
        HStack(spacing: 8) {
            if !isFirst { RoundButton(Words.back, Symbols.previous, size: 44, act: back).accessibilityIdentifier("page.back") }
            Spacer(minLength: 0)
            if hasDone { RoundButton(Words.done, Symbols.done, size: 44, act: done).accessibilityIdentifier("page.done") }
        }
        .padding(.top, top + 4)
        .padding(.horizontal, isWhole ? 12 : 0)
        // They are drawn over the list, and read before it.
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(1)
    }

    // MARK: Shades

    /// A low one for the clock, and a higher one for the round buttons as soon as something runs below them.
    private var upperShade: some View {
        ZStack(alignment: .top) {
            shade(top + 6, 0.7)
            shade(top + 78, 0.6).opacity(isScrolled ? 1 : 0).animation(Motion.words(isReduced), value: isScrolled)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The clock and the round buttons stand on a picture there, which may be a white one.
    private var pictureShade: some View {
        let height = top + 72
        return LinearGradient(stops: [.init(color: GalleryShade.tone.opacity(0.6), location: 0),
                                      .init(color: GalleryShade.tone.opacity(0.56), location: top / height),
                                      .init(color: GalleryShade.tone.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func shade(_ height: CGFloat, _ solid: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: Colors.ground, location: 0), .init(color: Colors.ground, location: solid),
                               .init(color: Colors.ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
    }

    private var lowerShade: some View {
        // Below a message the words of the list are gone already where its upper edge is, or they would stick out beside it.
        let solid: CGFloat = hasMessage ? 30 / (foot + 30) : 0.58
        return LinearGradient(stops: [.init(color: Colors.ground.opacity(0), location: 0),
                                      .init(color: Colors.ground.opacity(0.82), location: solid),
                                      .init(color: Colors.ground, location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: foot + 30)
            .animation(Motion.words(isReduced), value: hasMessage)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A page's own title. It is the first thing in the page's list, and goes up with it, unless it `isFixed` above the list.
struct PageTitle: View {
    nonisolated static let space = "page"

    let text: String
    let room: PlaceRoom
    let isFixed: Bool
    @Environment(\.isPageScrolled) private var isScrolled

    init(_ text: String, _ room: PlaceRoom, isFixed: Bool = false) {
        self.text = text
        self.room = room
        self.isFixed = isFixed
    }

    var body: some View {
        Text(text)
            .font(Styles.page)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(minHeight: 40)
            .padding(.top, room.title)
            .padding(.leading, room.side)
            .padding(.trailing, room.trailing + 8)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("page.title")
            .readFirst()
            // Only a yes or no, and it changes no place. While its page slides in, iOS may take a fixed one for scrolled.
            .onGeometryChange(for: Bool.self) { [isFixed] in
                !isFixed && $0.frame(in: .named(PageTitle.space)).minY < -20
            } action: { isScrolled.wrappedValue = $0 }
    }
}

extension View {
    /// VoiceOver begins here when the page or the panel has come, and again when the one over it is gone.
    func readFirst() -> some View { modifier(ReadFirst()) }
}

private struct ReadFirst: ViewModifier {
    @AccessibilityFocusState private var isRead: Bool
    @Environment(\.isPageRead) private var isPageRead
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($isRead)
            .task(id: isPageRead) {
                // Not before it stands in its place.
                guard isPageRead, isSpoken, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
                isRead = true
            }
    }
}

private struct PageRead: EnvironmentKey {
    static let defaultValue = true
}

private struct PageScrolled: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(false)
}

private extension EnvironmentValues {
    /// It is in front, and somebody has opened it. A panel always is.
    var isPageRead: Bool {
        get { self[PageRead.self] }
        set { self[PageRead.self] = newValue }
    }

    var isPageScrolled: Binding<Bool> {
        get { self[PageScrolled.self] }
        set { self[PageScrolled.self] = newValue }
    }
}
