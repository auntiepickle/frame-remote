import SwiftUI

/// The galleries that hang, and how long each piece stays.
struct HangingPage: View {
    let store: FrameStore
    let room: PlaceRoom
    @State private var taps = 0
    @State private var reading = GalleryReading()
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        let wall = CollectionWall(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(Place.hanging.title, room)
                VStack(alignment: .leading, spacing: 0) { list(wall) }
                    .padding(.top, 14)
                    .animation(Motion.words(isReduced), value: wall.hanging)
                    .deaf(after: taps, isNew: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
        .readsLists(store, $reading, isPulled: false)
    }

    @ViewBuilder private func list(_ wall: CollectionWall) -> some View {
        if let hanging = wall.hanging {
            VStack(spacing: room.isWhole ? 2 : 6) {
                if hanging.isEmpty {
                    HangingBand(name: CollectionWall.names([]), second: wall.row(former: nil)?.second ?? "", refs: current, room: room,
                                link: store.link)
                }
                ForEach(hanging, id: \.self) { band($0, canLeave: hanging.count > 1) }
            }
            .padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 0) {
                // In the place of the one that has just been taken off: what stands above it does not move.
                if let former = store.formerWall, former != hanging {
                    before(former)
                    Colors.line.frame(height: 1)
                }
                HangingTime(store: store, wall: wall)
                if !hanging.isEmpty {
                    Colors.line.frame(height: 1)
                    everything
                }
            }
            .padding(.horizontal, room.side)
        } else {
            GalleryNote(kind: .waiting(isAsking: store.link == .asking || store.link == .fresh)) {}
        }
    }

    // MARK: What hangs

    private func band(_ name: String, canLeave: Bool) -> some View {
        // nil: the lists do not have it.
        let gallery = store.gallery(name), cover = gallery?.covers?.first
        let refs = GalleryCover.refs(cover, cover.flatMap { store.pieces[$0.key] }, can: store.can, isSparing: model.sparesData)
        return HangingBand(name: name, second: gallery?.count.map { CollectionWall.pieces($0) } ?? "", refs: refs, room: room,
                           link: store.link, open: gallery == nil ? nil : { model.open(.gallery(name)) },
                           // Without the last one everything would hang.
                           takeOff: canLeave ? { change { store.takeOff(name) } } : nil)
    }

    /// Where everything hangs, the piece that hangs now stands for all of them.
    private var current: [PictureRef] {
        let piece = store.state?.media?.current.flatMap { store.pieces[$0.key] }
        return GalleryCover.refs(nil, piece, can: store.can, isSparing: model.sparesData)
    }

    // MARK: Rows

    private var everything: some View {
        Button { change { store.hangEverything() } } label: {
            Text("Hang everything")
                .font(Styles.button)
                .foregroundStyle(Colors.ink)
                .multilineTextAlignment(.leading)
                .hangingRow()
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .pale(store.link)
        .accessibilityIdentifier("hanging.everything")
    }

    /// Afterwards another button may stand where this one was.
    private func change(_ act: () -> Void) {
        taps += 1
        act()
    }

    private func before(_ former: [String]) -> some View {
        let isLarge = letters.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(CollectionWall.before(former))
                .font(Styles.second)
                .foregroundStyle(Colors.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            GalleryButton(title: Words.putBack) { change { store.putFormerWallBack() } }
                .fixedSize()
                .pale(store.link)
                .accessibilityLabel("\(Words.putBack) \(CollectionWall.names(former))")
                .accessibilityIdentifier("formerWall.putBack")
        }
        .hangingRow()
    }
}

private extension View {
    /// A row on the ground, without a field of its own: the pictures above it are what the page is about.
    func hangingRow() -> some View { padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading) }
}

/// What hangs, as a band like those of the Collection: its picture over the whole width, its name on it, and at the right the way off the
/// wall. A tap anywhere else opens it.
private struct HangingBand: View {
    let name: String
    /// How many pieces; empty: not known.
    let second: String
    let refs: [PictureRef]
    let room: PlaceRoom
    let link: LinkState
    var open: (() -> Void)? = nil
    var takeOff: (() -> Void)? = nil
    /// As large as in the Collection.
    @ScaledMetric(relativeTo: .title2) private var letter: CGFloat = 25
    @Environment(\.dynamicTypeSize) private var letters

    private var isLarge: Bool { letters.isAccessibilitySize }

    var body: some View {
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
        layout {
            words.frame(maxWidth: .infinity, alignment: .leading)
            if let takeOff {
                // As wide as its words, unless the largest letters would then lead it beyond the edge.
                GalleryButton(title: Words.takeOff, isWhite: true, act: takeOff)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: !isLarge, vertical: false)
                    .pale(link)
                    .accessibilityLabel("\(Words.takeOff): \(name)")
                    .accessibilityIdentifier("hanging.\(name).takeOff")
            }
        }
        .padding(.leading, room.isWhole ? 20 : 18)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: room.band, alignment: .bottomLeading)
        .background { picture }
        .clipShape(.rect(cornerRadius: room.isWhole ? 0 : 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var picture: some View {
        // Beside the button a long name takes two lines, and reaches up to where the shade has ended.
        let isHigh = isLarge || (takeOff != nil && name.count > 16)
        let shaded = GalleryPicture(refs: refs).overlay { GalleryShade(isWhole: isHigh) }.contentShape(.rect)
        let spoken = [name, second].filter { !$0.isEmpty }.joined(separator: ", ")
        if let open {
            Button(action: open) { shaded }
                .buttonStyle(Pressed())
                .accessibilityLabel(spoken)
                .accessibilityIdentifier("hanging.\(name)")
        } else {
            shaded
                .accessibilityElement()
                .accessibilityLabel(spoken)
                .accessibilityIdentifier("hanging.\(name)")
        }
    }

    /// The picture behind them says the same, and gets the tap.
    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name.unbroken)
                .font(.system(size: room.isWhole ? letter : letter * 0.88, weight: .medium, design: .serif))
                .lineLimit(isLarge ? 3 : 2)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.leading)
            if !second.isEmpty { Text(second).font(Styles.second).foregroundStyle(Colors.ink.opacity(0.86)).lineLimit(isLarge ? 2 : 1) }
        }
        .foregroundStyle(Colors.ink)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The time that the wall gives each piece: a menu, unless one of its galleries has a time of its own, which goes before it.
private struct HangingTime: View {
    let store: FrameStore
    let wall: CollectionWall
    @Environment(\.dynamicTypeSize) private var letters

    private static let title = "Time for each piece"

    var body: some View {
        let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                Text(HangingTime.title).font(Styles.button).frame(maxWidth: .infinity, alignment: .leading)
                if wall.timeSetter == nil { menu } else { Text(time).font(Styles.second.weight(.semibold)).fixedSize() }
            }
            .frame(minHeight: 44)
            if let setter = wall.timeSetter {
                Text("\(setter.name) has its own time.").font(Styles.second).foregroundStyle(Colors.faint)
                    .accessibilityIdentifier("hanging.time.own")
            }
        }
        .foregroundStyle(Colors.ink)
        .hangingRow()
    }

    private var minutes: Int? { wall.minutesEach.flatMap { Int(exactly: $0.rounded()) } }
    /// Empty for a moment after a Hang, until the frame has said it.
    private var time: String { wall.minutesEach.flatMap { PieceTime.text(minutes: $0) } ?? "" }

    private var menu: some View {
        Menu {
            Picker(HangingTime.title, selection: Binding(get: { minutes ?? 0 }, set: { choose($0) })) {
                ForEach(PieceTime.intervals(now: minutes), id: \.self) { minutes in
                    Text(PieceTime.text(minutes: Double(minutes)) ?? "").tag(minutes)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(time).monospacedDigit().fixedSize()
                Image(systemName: Symbols.menu).font(Styles.small)
            }
            .font(Styles.second.weight(.semibold))
            .foregroundStyle(Colors.ink)
            .padding(.horizontal, 15)
            .frame(minWidth: 44, minHeight: 44)
            .background(Colors.fill, in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(Pressed())
        .pale(store.link)
        .accessibilityLabel("\(HangingTime.title), \(time)")
        .accessibilityIdentifier("hanging.time")
    }

    private func choose(_ new: Int) {
        if new != minutes { store.setInterval(minutes: new) }
    }
}
