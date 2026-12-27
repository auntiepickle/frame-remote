import SwiftUI

/// The pieces of one gallery, or of Storage.
struct GalleryPage: View {
    let store: FrameStore
    let room: PlaceRoom
    /// nil: Storage.
    let name: String?
    @State private var reading = GalleryReading()
    @Environment(AppModel.self) private var model

    var body: some View {
        let gallery = name.flatMap { store.gallery($0) }, pieces = self.pieces(gallery)
        ScrollView {
            VStack(spacing: 0) {
                GalleryHead(store: store, room: room, name: name ?? Place.storage.title, count: count(gallery, pieces),
                            refs: refs(gallery, pieces), choice: gallery.map { CollectionWall(store).choice(for: $0) })
                if pieces.isEmpty { note(gallery) } else { grid(pieces) }
            }
            .deaf(after: 0, isNew: true)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
        .readsLists(store, $reading)
    }

    private func pieces(_ gallery: Gallery?) -> [Piece] {
        if name == nil { return store.storage }
        return gallery.map { store.pieces(of: $0) } ?? []
    }

    private func count(_ gallery: Gallery?, _ pieces: [Piece]) -> String {
        if name != nil { return (gallery?.count).map { CollectionWall.pieces($0) } ?? "" }
        // Empty, or not read yet: the line below says which.
        return pieces.isEmpty ? "" : "\(CollectionWall.pieces(pieces.count)), taken down"
    }

    private func refs(_ gallery: Gallery?, _ pieces: [Piece]) -> [PictureRef] {
        let cover = gallery?.covers?.first
        let piece = cover == nil ? pieces.first : cover.flatMap { store.pieces[$0.key] }
        return GalleryCover.refs(cover, piece, can: store.can, isSparing: model.sparesData)
    }

    private func grid(_ pieces: [Piece]) -> some View {
        let gap: CGFloat = room.isWhole ? 2 : 6
        let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: Columns.tiles(in: room.width))
        return LazyVGrid(columns: columns, spacing: gap) {
            ForEach(pieces) { piece in
                GalleryTile(deeds: GalleryDeeds(store: store, piece: piece, isWhole: room.isWhole, model: model), isStored: name == nil) {
                    model.open(.piece(piece.key))
                }
            }
        }
        .padding(.top, gap)
    }

    private func note(_ gallery: Gallery?) -> some View {
        let empty = name == nil ? "Nothing is here. What you take down waits here."
            : gallery == nil ? "This gallery is no longer on the frame." : "Nothing is in this gallery."
        return GalleryNote(kind: .of(store.link, hasLists: store.listsAt != nil, hasFailed: reading.hasFailed, empty: empty)) {
            reading.tries += 1
        }
    }
}

/// The picture at the top, with the gallery's name on it. It goes up with the list.
private struct GalleryHead: View {
    let store: FrameStore
    let room: PlaceRoom
    let name: String
    let count: String
    let refs: [PictureRef]
    /// nil: Storage, or a gallery that is gone. Neither can be hung.
    let choice: CollectionWall.Choice?
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        words
            .padding(.leading, room.isWhole ? 20 : 18)
            .padding(.trailing, 14)
            .padding(.bottom, 12)
            // Below the clock and the round buttons, however large the letters are.
            .padding(.top, room.title)
            .frame(maxWidth: .infinity, minHeight: room.isWhole ? 250 : 170, alignment: .bottomLeading)
            .background { GalleryPicture(refs: refs).overlay { GalleryShade(isWhole: letters.isAccessibilitySize) } }
            .clipShape(.rect(cornerRadius: room.isWhole ? 0 : 18, style: .continuous))
    }

    @ViewBuilder private var words: some View {
        let isLarge = letters.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            Text(name.unbroken)
                .font(Styles.title)
                .lineLimit(isLarge ? 3 : 1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel(name)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.title")
                .readFirst()
            if isLarge {
                counted
                hang
            } else {
                HStack(spacing: 8) {
                    counted
                    Spacer(minLength: 0)
                    hang
                }
                .frame(minHeight: 44)
            }
        }
        .foregroundStyle(Colors.ink)
    }

    @ViewBuilder private var counted: some View {
        if !count.isEmpty { Text(count).font(Styles.second).foregroundStyle(Colors.ink.opacity(0.86)) }
    }

    @ViewBuilder private var hang: some View {
        if let choice { GalleryHang(store: store, name: name, choice: choice) }
    }
}
