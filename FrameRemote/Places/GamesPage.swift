import SwiftUI

/// What the frame can play by itself: the drawn games as pictures, and below them its cartridges.
struct GamesPage: View {
    let store: FrameStore
    let room: PlaceRoom
    @State private var reading = GalleryReading()
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters

    private static let empty = "No games on this frame."
    private var arcade: GamesArcade { .of(store) }

    /// When the cartridges are read.
    private struct Wish: Equatable {
        var isFresh: Bool
        var hasCabinet: Bool
        var tries: Int
    }

    /// When the frame is asked which of them plays.
    private struct Watch: Equatable {
        var isFresh: Bool
        var isRead: Bool
        var key: PieceKey?
    }

    var body: some View {
        // The piece that holds the cartridges is no game of its own: they stand in its place.
        let games = store.games, drawn = games.filter { !$0.holdsCartridges }, hasCabinet = drawn.count < games.count
        let now = arcade.moment(store), isFresh = store.link == .fresh
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(Place.games.title, room)
                Text("The frame plays. You watch.")
                    .font(Styles.second)
                    .foregroundStyle(Colors.faint)
                    .padding(.leading, room.side)
                    .padding(.trailing, room.trailing + 8)
                if games.isEmpty {
                    GalleryNote(kind: .of(store.link, hasLists: store.listsAt != nil, hasFailed: reading.hasFailed,
                                          empty: GamesPage.empty)) { reading.tries += 1 }
                } else {
                    if !drawn.isEmpty { grid(drawn, now) }
                    if hasCabinet { cartridges(now, isAlone: drawn.isEmpty) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
        .onAppear { arcade.opens(store) }
        .refreshable { [arcade, store] in await arcade.refresh(store) }
        .readsLists(store, $reading, isPulled: false)
        .task(id: Wish(isFresh: isFresh, hasCabinet: hasCabinet, tries: arcade.tries)) {
            if isFresh, hasCabinet { await arcade.read(store) }
        }
        .task(id: Watch(isFresh: isFresh, isRead: arcade.cartridges != nil, key: store.state?.media?.current?.key)) {
            if isFresh, arcade.cartridges != nil { await arcade.watch(store) }
        }
    }

    // MARK: Drawn games

    private func grid(_ games: [Piece], _ now: GamesNow) -> some View {
        // With the largest letters one below the other, its words at the right of its picture.
        let count = letters.isAccessibilitySize ? 1 : GamesGrid.columns(in: room.width - 2 * room.side)
        let columns = Array(repeating: GridItem(.flexible(), spacing: GamesGrid.gap, alignment: .top), count: count)
        // All buttons of a row stand at the same height.
        let hasLongName = games.contains { ($0.title ?? "").count > 12 }
        return LazyVGrid(columns: columns, spacing: 22) {
            ForEach(games) { piece in
                GamesTile(store: store, piece: piece, step: now.step(of: piece), isWhole: room.isWhole, hasLongName: hasLongName)
            }
        }
        .padding(.top, room.isWhole ? 20 : 12)
        .padding(.horizontal, room.side)
    }

    // MARK: Cartridges

    /// `isAlone`: there are no other games.
    @ViewBuilder private func cartridges(_ now: GamesNow, isAlone: Bool) -> some View {
        if let all = arcade.cartridges, !all.isEmpty || !isAlone {
            // Only where at least one of them moves: else there would be the same picture in each row.
            let cabinet = store.games.first { $0.holdsCartridges }, clips = model.pictures.moving.list
            let hasPictures = all.contains { clip($0, in: cabinet).map { clips[$0] != nil } == true }
            let refs = hasPictures ? GalleryCover.refs(nil, cabinet, can: store.can, isSparing: model.sparesData) : []
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(GamesShelf.shelves(all).enumerated()), id: \.offset) { number, shelf in
                    if !shelf.name.isEmpty {
                        Text(shelf.name)
                            .font(.title3.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, room.isWhole ? 26 : 20)
                            .padding(.bottom, 8)
                    }
                    ForEach(GamesLine.lines(shelf.cartridges, on: number)) { line in
                        GamesRow(cartridge: line.cartridge, refs: refs, clip: clip(line.cartridge, in: cabinet),
                                 isNarrow: room.width - 2 * room.side < 500,
                                 step: now.step(of: line.cartridge), words: now.words(for: line.cartridge),
                                 link: store.link, isOff: now.isOff, isFirst: line.index == 0) { arcade.play(line.cartridge, store) }
                    }
                }
            }
            .padding(.horizontal, room.side)
        } else {
            GalleryNote(kind: .of(store.link, hasLists: arcade.cartridges != nil, hasFailed: arcade.hasFailed,
                                  empty: GamesPage.empty)) { arcade.readAgain() }
        }
    }

    private func clip(_ cartridge: Cartridge, in cabinet: Piece?) -> PieceKey? {
        guard let cabinet, let name = cartridge.cartridge else { return nil }
        return ClipList.key(cabinet.key, cartridge: name)
    }
}

/// Two cartridges may have the same name and neither an id, so a line goes by its place. The shelf belongs to it: where the first line
/// of each shelf is called the same, a lazy stack leaves all but one of them empty.
struct GamesLine: Identifiable {
    let id: String
    let index: Int
    let cartridge: Cartridge

    static func lines(_ cartridges: [Cartridge], on shelf: Int) -> [GamesLine] {
        cartridges.enumerated().map { GamesLine(id: "\(shelf).\($0.offset)", index: $0.offset, cartridge: $0.element) }
    }
}

/// A drawn game. Its picture opens it, as in a gallery.
private struct GamesTile: View {
    let store: FrameStore
    let piece: Piece
    let step: GamesStep
    let isWhole: Bool
    let hasLongName: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let deeds = GalleryDeeds(store: store, piece: piece, isWhole: isWhole, model: model), name = deeds.name.title
        let form = RoundedRectangle(cornerRadius: 6, style: .continuous), isLarge = letters.isAccessibilitySize
        let layout = isLarge ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        layout {
            Button { model.open(.piece(piece.key)) } label: {
                GalleryPicture(refs: GalleryCover.refs(nil, piece, can: store.can, isSparing: model.sparesData))
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .clipShape(form)
                    .contentShape(form)
            }
            .buttonStyle(Pressed())
            .frame(maxWidth: isLarge ? 120 : .infinity)
            .accessibilityLabel(name)
            .accessibilityIdentifier("game.\(piece.key)")
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(Styles.button)
                    .lineLimit(isLarge ? 4 : 2, reservesSpace: hasLongName && !isLarge)
                    .minimumScaleFactor(0.85)
                Text("Plays itself").font(Styles.second).foregroundStyle(Colors.faint)
                GamesSign(step: step, name: name, link: store.link, isNarrow: true) { deeds.hang() }
                    .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct GamesRow: View {
    let cartridge: Cartridge
    /// The cabinet's picture, over which the cartridge's own clip plays. None: a row without a picture.
    let refs: [PictureRef]
    let clip: PieceKey?
    /// Beside a picture and the button the name would have no room.
    let isNarrow: Bool
    let step: GamesStep
    let words: String?
    let link: LinkState
    let isOff: Bool
    let isFirst: Bool
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let isLarge = letters.isAccessibilitySize, isBelow = isLarge || isNarrow && !refs.isEmpty
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        let beside = isBelow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if !refs.isEmpty {
                GalleryPicture(refs: refs, cartridge: clip)
                    .frame(width: isLarge ? 90 : 54, height: isLarge ? 160 : 96)
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
            }
            beside {
                name(isLarge: isLarge)
                if step != .nothing { sign(isLarge: isLarge, isBelow: isBelow) }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 66)
        .overlay(alignment: .top) { if !isFirst { Colors.line.frame(height: 1) } }
    }

    private func name(isLarge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(cartridge.title).font(Styles.button).lineLimit(isLarge ? 5 : 2)
            if let words { Text(words).font(Styles.second).foregroundStyle(Colors.faint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func sign(isLarge: Bool, isBelow: Bool) -> some View {
        ZStack(alignment: isBelow ? .leading : .trailing) {
            // The wider of the two keeps its room, and so the name beside it never moves.
            Group {
                GamesSign(step: .play(PieceStep.title(isGame: true, isOff: isOff)), name: "", link: link) {}
                GamesSign(step: .asking, name: "", link: link) {}
            }
            .hidden()
            .accessibilityHidden(true)
            GamesSign(step: step, name: cartridge.title, link: link, play: play)
        }
        .fixedSize(horizontal: !isLarge, vertical: false)
    }
}

/// The button of a game, or what has become of it, in the same place.
private struct GamesSign: View {
    let step: GamesStep
    let name: String
    let link: LinkState
    /// Below a picture, and as wide as that.
    var isNarrow = false
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        ZStack(alignment: .leading) {
            switch step {
            case .nothing:
                EmptyView()
            case .play(let title):
                Button(action: play) { key(title) }
                    .buttonStyle(Pressed())
                    .pale(link)
                    .accessibilityLabel("\(title), \(name)")
                    .accessibilityIdentifier("game.\(name).play")
            case .asking:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(Colors.ink)
                    Text("Asking the frame…").lineLimit(2).minimumScaleFactor(0.8)
                }
                .foregroundStyle(Colors.faint)
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("game.\(name).asking")
            case .hangs:
                GalleryMark()
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("game.\(name).wall")
            }
        }
        .font(Styles.second.weight(.semibold))
        .animation(Motion.words(isReduced), value: step)
    }

    private func key(_ title: String) -> some View {
        // Larger letters get a second line rather than losing the end of the word.
        let isLarge = isNarrow ? letters > .large : letters.isAccessibilitySize
        return HStack(spacing: isNarrow ? 5 : 7) {
            // "Turn on and play" needs all of the width below a picture.
            if !isNarrow || title == Words.play { Image(systemName: Symbols.play).imageScale(.small).accessibilityHidden(true) }
            Text(title).lineLimit(isLarge ? 2 : 1).minimumScaleFactor(isNarrow ? 0.75 : 0.8).multilineTextAlignment(.center)
        }
        .foregroundStyle(Colors.ink)
        .padding(.horizontal, isNarrow ? 6 : 15)
        .padding(.vertical, 4)
        .frame(maxWidth: isNarrow ? .infinity : nil, minHeight: 44)
        .background(Colors.fill, in: .rect(cornerRadius: 22, style: .continuous))
        .contentShape(.rect)
    }
}
