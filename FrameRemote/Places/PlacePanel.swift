import SwiftUI

/// A piece of glass below the wall, or in the place of its words. Its height is given. What stands on it comes from the files beside this
/// one, without a list of its own: the panel scrolls what has no room.
struct PlacePanel: View {
    let store: FrameStore
    let place: Place
    /// The one that a piece's panel is about.
    let piece: WallPiece?
    let line: WallLine?
    let deeds: WallDeeds
    let act: (WallLine.Act) -> Void
    /// One step, and all the way.
    let back: () -> Void
    let done: () -> Void

    @Environment(\.dynamicTypeSize) private var letters
    private static let form = RoundedRectangle(cornerRadius: 34, style: .continuous)

    var body: some View {
        // The glass stays while what stands on it changes.
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                head
                // What has to be said, and else stands on the capsule or under the title. It does not scroll: a tap further down has to be
                // answered in sight.
                if let line, line.short != nil {
                    TimeLine(line: line, isTight: false, act: act).frame(minHeight: Panel.line, alignment: .top).padding(.horizontal, 18)
                }
                list
            }
            .id(place)
            .transition(Motion.swap)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(PlacePanel.form)
        .onGlass(PlacePanel.form, isTouched: false)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, back)
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 10) {
            if place.isDeeper { FlatButton(Words.back, Symbols.previous, act: back).accessibilityIdentifier("page.back") }
            VStack(alignment: .leading, spacing: 0) {
                if let piece {
                    Text(piece.title.unbroken).font(Styles.title).lineLimit(letters.isAccessibilitySize ? 3 : 2).minimumScaleFactor(0.7)
                        .accessibilityLabel(piece.title)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("page.title")
                        .readFirst()
                    if !piece.second.isEmpty {
                        Text(piece.second).font(Styles.second).foregroundStyle(Colors.faint)
                            .lineLimit(letters.isAccessibilitySize ? 2 : 1)
                    }
                } else {
                    Text(place.title).font(Styles.page).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("page.title")
                        .readFirst()
                }
            }
            .frame(minHeight: 44)
            Spacer(minLength: 0)
            FlatButton(Words.done, Symbols.done, act: close).accessibilityIdentifier("page.done")
        }
        .padding(.top, 14)
        .padding(.leading, place.isDeeper ? 10 : 18)
        .padding(.trailing, 10)
        .contentShape(.rect)
        // The list below scrolls, so only the head can be pulled.
        .gesture(DragGesture(minimumDistance: 16).onEnded { if $0.translation.height > 60 { close() } })
    }

    /// The X, and a pull at the head.
    private func close() { if place.isDeeper { done() } else { back() } }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 18)
        }
        .scrollBounceBehavior(.basedOnSize)
        .fadesBelow()
    }

    @ViewBuilder private var content: some View {
        switch place {
        case .piece: if let piece { PiecePanel(store: store, piece: piece, deeds: deeds) }
        case .frame: FramePanel(store: store)
        case .more: MorePanel(store: store)
        case .connection: ConnectionPanel(store: store)
        case .collection, .games, .gallery, .storage, .hanging: EmptyView()     // pages
        }
    }
}

/// A round button on glass, and so without glass of its own.
struct FlatButton: View {
    let title: String
    let symbol: String
    let act: () -> Void

    init(_ title: String, _ symbol: String, act: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.act = act
    }

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 34, height: 34)
                .background(Colors.fill, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityLabel(title)
    }
}
