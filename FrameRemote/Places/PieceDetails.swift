import SwiftUI

/// How long a piece stays on the wall, and in which galleries it is. Without a list and without space around it: it stands in a panel, or
/// beside the picture. For a piece that lies in Storage, or that the lists do not have, there is nothing.
struct PieceDetails: View {
    let store: FrameStore
    let piece: WallPiece
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        if let known = store.pieces[piece.key], known.hidden != true {
            let wall = CollectionWall(store), galleries = wall.galleries(with: piece.key)
            VStack(alignment: .leading, spacing: 14) {
                time(known, wall)
                if !galleries.isEmpty { chips(galleries) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Time on the wall

    private func time(_ known: Piece, _ wall: CollectionWall) -> some View {
        let current = store.state?.media?.current.flatMap { $0.key == piece.key ? $0 : nil }
        let isGame = known.isGame || current?.isGame == true
        let own = PieceTime.own(known, current) ?? Hold()
        return VStack(alignment: .leading, spacing: 8) {
            label("Time on the wall", PieceTime.now(piece.key, known, current, wall))
            field(PieceTime.choices(isGame: isGame), own)
        }
    }

    @ViewBuilder private func label(_ title: String, _ value: String?) -> some View {
        let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title).font(Styles.second.weight(.semibold)).foregroundStyle(Colors.ink).accessibilityAddTraits(.isHeader)
            if let value {
                Text(value).font(Styles.second).foregroundStyle(Colors.faint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: letters.isAccessibilitySize ? .leading : .trailing)
                    .accessibilityIdentifier("piece.time.now")
            }
        }
    }

    /// One field with all choices, as wide as the panel. The largest letters get a row for each.
    @ViewBuilder private func field(_ choices: [PieceTime.Choice], _ own: Hold) -> some View {
        if letters.isAccessibilitySize {
            VStack(spacing: 3) { buttons(choices, own) }
                .padding(3)
                .background(Colors.fill, in: .rect(cornerRadius: 25, style: .continuous))
        } else {
            Shares { buttons(choices, own) }
                .padding(3)
                .frame(height: 50)
                .background(Colors.fill, in: .capsule)
        }
    }

    private func buttons(_ choices: [PieceTime.Choice], _ own: Hold) -> some View {
        ForEach(choices) { choice in
            let isOn = choice.hold == own
            Button { if !isOn { store.setHold(choice.hold, piece.key) } } label: {
                Text(choice.title)
                    .font(Styles.second.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isOn ? Colors.onInk : Colors.ink)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
                    .background(isOn ? Colors.on : Color.clear, in: .rect(cornerRadius: 22, style: .continuous))
                    .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .pale(store.link)
            .accessibilityLabel("\(choice.title), \(piece.title)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("piece.time.\(choice.title)")
        }
    }

    // MARK: Galleries

    private func chips(_ galleries: [Gallery]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label("In galleries", nil)
            PieceChips {
                ForEach(galleries) { gallery in
                    Button { open(gallery.name) } label: {
                        HStack(spacing: 5) {
                            Text(gallery.name).lineLimit(1)
                            Image(systemName: Symbols.next).imageScale(.small).accessibilityHidden(true)
                        }
                        .font(Styles.second.weight(.semibold))
                        .foregroundStyle(Colors.ink)
                        .padding(.horizontal, 15)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Colors.fill, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(Pressed())
                    .accessibilityHint("Opens the gallery")
                    .accessibilityIdentifier("piece.gallery.\(gallery.name)")
                }
            }
        }
    }

    /// Mostly somebody has come from there, and then it is the way back.
    private func open(_ gallery: String) {
        if model.way.dropLast().last == .gallery(gallery) { model.back() } else { model.open(.gallery(gallery)) }
    }
}
