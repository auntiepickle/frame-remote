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
    /// On the Duo this button stands in iOS's column.
    let hasDone: Bool
    let back: () -> Void
    let done: () -> Void

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .top) { if isWhole, !beginsWithPicture { upperShade } }
            .overlay(alignment: .bottom) { if isWhole { lowerShade } }
            .overlay(alignment: .top) { buttons }
            .overlay(alignment: .leading) { if isWhole, !isFirst { edge } }
            .background { if isWhole { Colors.ground } }
            .contentShape(.rect)
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape) { if isFirst { done() } else { back() } }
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
        PlaceRoom(isWhole: isWhole, width: width, top: top, title: top + (isFirst ? 6 : 60), trailing: hasDone ? 60 : 0, foot: foot)
    }

    /// Its picture reaches up to the edge of the screen, behind the clock.
    private var beginsWithPicture: Bool {
        switch place {
        case .gallery, .storage: return true
        default: return false
        }
    }

    private var buttons: some View {
        GlassTogether {
            HStack(spacing: 8) {
                if !isFirst { RoundButton("Back", Symbols.previous, size: 44, act: back).accessibilityIdentifier("page.back") }
                Spacer(minLength: 0)
                if hasDone { RoundButton(Words.done, Symbols.done, size: 44, act: done).accessibilityIdentifier("page.done") }
            }
        }
        .padding(.top, top + 4)
        .padding(.horizontal, isWhole ? 12 : 0)
    }

    // MARK: Shades

    private var upperShade: some View {
        LinearGradient(stops: [.init(color: Colors.ground, location: 0), .init(color: Colors.ground, location: 0.7),
                               .init(color: Colors.ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: top + 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    let text: String
    let room: PlaceRoom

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
    }
}
