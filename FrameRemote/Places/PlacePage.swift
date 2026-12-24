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
        content
            .environment(\.isPageScrolled, $isScrolled)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(PageTitle.space))
            .overlay(alignment: .top) { if isWhole, !beginsWithPicture { upperShade } }
            .overlay(alignment: .bottom) { if isWhole { lowerShade } }
            .overlay(alignment: .top) { if hasButtons { buttons } }
            .overlay(alignment: .leading) { if isWhole, !isFirst { edge } }
            .background { if isWhole { Colors.ground } }
            .contentShape(.rect)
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

    private func shade(_ height: CGFloat, _ solid: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: Colors.ground, location: 0), .init(color: Colors.ground, location: solid),
                               .init(color: Colors.ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
    }

    private var lowerShade: some View {
        LinearGradient(stops: [.init(color: Colors.ground.opacity(0), location: 0),
                               .init(color: Colors.ground.opacity(0.82), location: 0.58),
                               .init(color: Colors.ground, location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: foot + 30)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// As everywhere in iOS: a finger from the left edge leads back.
    private var edge: some View {
        Color.clear
            .frame(width: 16)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 24).onEnded { if $0.translation.width > 60 { back() } })
            .accessibilityHidden(true)
    }
}

/// A page's own title. It is the first thing in the page's list, and goes up with it.
struct PageTitle: View {
    nonisolated static let space = "page"

    let text: String
    let room: PlaceRoom
    @Environment(\.isPageScrolled) private var isScrolled

    init(_ text: String, _ room: PlaceRoom) {
        self.text = text
        self.room = room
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
            // Only a yes or no, and it changes no place.
            .onGeometryChange(for: Bool.self) { $0.frame(in: .named(PageTitle.space)).minY < -20 } action: { isScrolled.wrappedValue = $0 }
    }
}

private struct PageScrolled: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(false)
}

private extension EnvironmentValues {
    var isPageScrolled: Binding<Bool> {
        get { self[PageScrolled.self] }
        set { self[PageScrolled.self] = newValue }
    }
}
