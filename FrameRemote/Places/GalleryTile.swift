import SwiftUI

/// A piece among the others of its gallery, or in Storage. A tap opens it; what can be done without that stands in iOS's own menu.
struct GalleryTile: View {
    let deeds: GalleryDeeds
    let isStored: Bool
    let open: () -> Void
    @State private var isAsking = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let form = RoundedRectangle(cornerRadius: deeds.isWhole ? 0 : 8, style: .continuous), piece = deeds.piece
        Button(action: open) {
            GalleryPicture(refs: GalleryCover.refs(nil, piece, can: deeds.store.can, isSparing: model.sparesData))
                .aspectRatio(9 / 16, contentMode: .fit)
                .overlay(alignment: .bottom) { marks }
                .clipShape(form)
                // Beside the wall it can be seen which one the panel is about.
                .overlay { if model.way.last == .piece(piece.key) { form.strokeBorder(Colors.ink, lineWidth: 3) } }
                .contentShape(form)
        }
        .buttonStyle(Pressed())
        // Lifted from the list it is a card, and has a card's corners.
        .contentShape(.contextMenuPreview, .rect(cornerRadius: deeds.isWhole ? 20 : 8, style: .continuous))
        .contextMenu { menu }
        .confirmationDialog("Delete “\(deeds.name.title)” from the frame?", isPresented: $isAsking, titleVisibility: .visible) {
            Button(Words.delete, role: .destructive) { deeds.delete() }
        } message: {
            Text("It can’t be brought back.")
        }
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("piece.\(piece.key)")
    }

    private var marks: some View {
        HStack(spacing: 6) {
            if deeds.hangs {
                GalleryMark()
                    .font(Styles.small)
                    .minimumScaleFactor(0.7)
                    .padding(.leading, 10)
                    .padding(.trailing, 12)
                    .frame(minHeight: 30)
                    .background(GalleryTile.dark, in: .capsule)
            }
            Spacer(minLength: 0)
            if deeds.piece.favourite == true {
                Image(systemName: Symbols.more)
                    .font(Styles.small)
                    .foregroundStyle(Colors.ink)
                    .frame(minWidth: 30, minHeight: 30)
                    .background(GalleryTile.dark, in: .circle)
            }
        }
        .padding(8)
        // They lie on a picture whose size stays.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private static let dark = Color(red: 18 / 255, green: 15 / 255, blue: 12 / 255).opacity(0.86)

    @ViewBuilder private var menu: some View {
        if isStored {
            Button { deeds.putBack() } label: { Label(Words.putBack, systemImage: Symbols.putBack) }
            if !deeds.piece.isOneOfSeveral {
                Button(role: .destructive) { isAsking = true } label: { Label(Words.delete, systemImage: Symbols.trash) }
            }
        } else {
            let isResting = deeds.isResting
            if !deeds.hangs, !isResting {
                Button { deeds.hang() } label: {
                    Label(PieceStep.title(isGame: deeds.piece.isGame, isOff: deeds.store.isScreenOff), systemImage: Symbols.frame)
                }
            }
            Group {
                Toggle(isOn: Binding(get: { deeds.piece.less == true }, set: { _ in deeds.toggleLess() })) {
                    Label(Words.less, systemImage: Symbols.less)
                }
                Button { deeds.takeDown() } label: { Label(Words.takeDown, systemImage: Symbols.takeDown) }
                Toggle(isOn: Binding(get: { deeds.piece.favourite == true }, set: { _ in deeds.toggleHeart() })) {
                    Label(Words.heart, systemImage: Symbols.more)
                }
            }
            .disabled(isResting)
        }
    }

    private var spoken: String {
        var parts = [deeds.name.title]
        if deeds.hangs { parts.append(Words.hanging) }
        if deeds.piece.favourite == true { parts.append(Words.heart) }
        return parts.joined(separator: ", ")
    }
}
