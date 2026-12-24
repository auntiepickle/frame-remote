import SwiftUI

/// The galleries that hang, and how long each piece stays.
struct HangingPage: View {
    let store: FrameStore
    let room: PlaceRoom
    @State private var taps = 0
    @State private var reading = GalleryReading()
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        let wall = CollectionWall(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(Place.hanging.title, room)
                VStack(alignment: .leading, spacing: 8) { cards(wall) }
                    .padding(.top, 14)
                    .padding(.horizontal, room.isWhole ? 12 : 0)
                    .animation(Motion.words(isReduced), value: wall.hanging)
                    .deaf(after: taps, isNew: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
        .readsLists(store, $reading)
    }

    @ViewBuilder private func cards(_ wall: CollectionWall) -> some View {
        if let hanging = wall.hanging {
            if hanging.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(CollectionWall.names([])).font(Styles.name)
                    if let second = wall.row(former: nil)?.second, !second.isEmpty {
                        Text(second).font(Styles.second).foregroundStyle(Colors.faint)
                    }
                }
                .accessibilityElement(children: .combine)
                .card()
            }
            ForEach(hanging, id: \.self) { name in
                HangingRow(store: store, name: name, gallery: store.gallery(name), canLeave: hanging.count > 1,
                           open: { model.open(.gallery(name)) }, takeOff: { change { store.takeOff(name) } })
            }
            // In the place of the one that has just been taken off: what stands above it does not move.
            if let former = store.formerWall, former != hanging { before(former) }
            HangingTime(store: store, wall: wall)
            if !hanging.isEmpty {
                Button { change { store.hangEverything() } } label: {
                    Text("Hang everything").font(Styles.button).foregroundStyle(Colors.ink)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Colors.fill, in: .rect(cornerRadius: 25, style: .continuous))
                        .contentShape(.rect)
                }
                .buttonStyle(Pressed())
                .pale(store.link)
                .accessibilityIdentifier("hanging.everything")
            }
        } else {
            GalleryNote(kind: .waiting(isAsking: store.link == .asking || store.link == .fresh)) {}
        }
    }

    /// Afterwards another button may stand where this one was.
    private func change(_ act: () -> Void) {
        taps += 1
        act()
    }

    private func before(_ former: [String]) -> some View {
        HStack(spacing: 8) {
            Text(CollectionWall.before(former)).font(Styles.second).foregroundStyle(Colors.ink)
            Spacer(minLength: 0)
            GalleryButton(title: Words.putBack) { change { store.putFormerWallBack() } }
                .fixedSize()
                .pale(store.link)
                .accessibilityLabel("\(Words.putBack) \(CollectionWall.names(former))")
                .accessibilityIdentifier("formerWall.putBack")
        }
        .card()
    }
}

private extension View {
    func card() -> some View {
        padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Colors.fill, in: .rect(cornerRadius: 20, style: .continuous))
    }
}

/// One gallery that hangs. A tap opens it.
private struct HangingRow: View {
    let store: FrameStore
    let name: String
    /// nil: the lists do not have it.
    let gallery: Gallery?
    /// Without the last one everything would hang.
    let canLeave: Bool
    let open: () -> Void
    let takeOff: () -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button(action: open) {
                HStack(spacing: 13) {
                    GalleryPicture(refs: refs).frame(width: 29, height: 52).clipShape(.rect(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(Styles.name).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                        if let count = gallery?.count {
                            Text(CollectionWall.pieces(count)).font(Styles.second).foregroundStyle(Colors.faint)
                        }
                    }
                    .foregroundStyle(Colors.ink)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .allowsHitTesting(gallery != nil)
            .accessibilityIdentifier("hanging.\(name)")
            if canLeave {
                GalleryButton(title: Words.takeOff, act: takeOff)
                    .fixedSize()
                    .pale(store.link)
                    .accessibilityLabel("\(Words.takeOff): \(name)")
                    .accessibilityIdentifier("hanging.\(name).takeOff")
            }
        }
        .card()
    }

    private var refs: [PictureRef] {
        let cover = gallery?.covers?.first
        return Array(GalleryCover.refs(cover, nil, can: [], isSparing: true).prefix(1))
    }
}

/// The time that the wall gives each piece: a menu, unless one of its galleries has a time of its own, which goes before it.
private struct HangingTime: View {
    let store: FrameStore
    let wall: CollectionWall

    private static let title = "Time for each piece"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(HangingTime.title).font(Styles.button)
                Spacer(minLength: 8)
                if wall.timeSetter == nil { menu } else { Text(time).font(Styles.second.weight(.semibold)).padding(.trailing, 6) }
            }
            .frame(minHeight: 44)
            if let setter = wall.timeSetter {
                Text("\(setter.name) has its own time.").font(Styles.second).foregroundStyle(Colors.faint)
                    .accessibilityIdentifier("hanging.time.own")
            }
        }
        .foregroundStyle(Colors.ink)
        .card()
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
                Text(time).monospacedDigit()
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
