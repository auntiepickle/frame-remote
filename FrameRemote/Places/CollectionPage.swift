import SwiftUI

/// Every gallery of the frame, and what hangs.
struct CollectionPage: View {
    let store: FrameStore
    let room: PlaceRoom
    /// Something has been hung since the page was opened, and only then the row offers what hung before. What the store remembers may be
    /// from last week.
    @State private var hasHung = false
    /// What hung when nothing was being changed.
    @State private var settled: [String]?
    @State private var reading = GalleryReading()
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // With the largest letters, or on an iPhone on its side, a head that stands still would leave the list no room.
        let wall = CollectionWall(store), isFixed = !letters.isAccessibilitySize && height != .compact
        VStack(spacing: 0) {
            if isFixed { head(wall, isFixed: true) }
            ScrollView {
                VStack(spacing: 0) {
                    if !isFixed { head(wall, isFixed: false) }
                    LazyVStack(alignment: .leading, spacing: 0) { list(wall) }
                }
            }
            .contentMargins(.bottom, room.foot, for: .scrollContent)
            .mask {
                // The list fades out below the row, whatever lies behind the page.
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: isFixed ? 16 : 0)
                    Color.black
                }
            }
        }
        .readsLists(store, $reading)
        .onChange(of: store.hanging, initial: true) { if !store.isWaiting(.hang) { settled = store.hanging } }
        .onChange(of: store.isWaiting(.hang)) { _, isWaiting in
            guard !isWaiting else { return }
            // After a no of the frame everything hangs as before.
            if store.hanging != settled { hasHung = true }
            settled = store.hanging
        }
    }

    private func head(_ wall: CollectionWall, isFixed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(Place.collection.title, room, isFixed: isFixed)
            CollectionRow(store: store, row: wall.row(former: former)) { model.open(.hanging) }
                .padding(.top, room.isWhole ? 14 : 8)
                .padding(.horizontal, room.isWhole ? 12 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var former: [String]? { hasHung || store.isWaiting(.hang) ? store.formerWall : nil }

    @ViewBuilder private func list(_ wall: CollectionWall) -> some View {
        let groups = store.groups.filter { !$0.galleries.isEmpty }
        if groups.isEmpty {
            nothing
        } else {
            ForEach(groups) { group in
                Text(group.name)
                    .font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, room.isWhole ? 24 : 20)
                    .padding(.bottom, 10)
                    .padding(.horizontal, room.side)
                ForEach(group.galleries) { gallery in
                    GalleryBand(store: store, gallery: gallery, choice: wall.choice(for: gallery), isWhole: room.isWhole,
                                height: room.band) {
                        model.open(.gallery(gallery.name))
                    }
                    .padding(.bottom, room.isWhole ? 2 : 6)
                }
            }
        }
        if store.listsAt != nil { storage }
    }

    @ViewBuilder private var nothing: some View {
        let kind = GalleryNote.Kind.of(store.link, hasLists: store.listsAt != nil, hasFailed: reading.hasFailed,
                                       empty: "No gallery is on this frame yet.")
        ZStack {
            if case .waiting = kind {
                VStack(spacing: room.isWhole ? 2 : 6) {
                    ForEach(0..<4, id: \.self) { _ in GalleryBlank(isWhole: room.isWhole, height: room.band) }
                }
            }
            GalleryNote(kind: kind) { reading.tries += 1 }
        }
        .padding(.top, 24)
    }

    private var storage: some View {
        let count = store.storage.count
        return Button { model.open(.storage) } label: {
            HStack(spacing: 6) {
                Text(Words.storage).font(Styles.button)
                Spacer(minLength: 8)
                Text(count == 0 ? "Empty" : CollectionWall.pieces(count)).font(Styles.second).foregroundStyle(Colors.faint)
                Image(systemName: Symbols.next).font(Styles.small).foregroundStyle(Colors.faint).accessibilityHidden(true)
            }
            .foregroundStyle(Colors.ink)
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .background(Colors.fill, in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityIdentifier("collection.storage")
        .padding(.top, room.isWhole ? 22 : 16)
        .padding(.horizontal, room.isWhole ? 20 : 0)
    }
}
