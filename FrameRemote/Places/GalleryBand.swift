import SwiftUI

/// A gallery among the others: its picture over the whole width, its name on it, and at the right Hang. A tap anywhere else opens it.
struct GalleryBand: View {
    let store: FrameStore
    let gallery: Gallery
    let choice: CollectionWall.Choice
    /// From one edge of the window to the other; else a card beside the wall.
    let isWhole: Bool
    let height: CGFloat
    let open: () -> Void
    /// Between two of iOS's own styles, and it grows as they do.
    @ScaledMetric(relativeTo: .title2) private var letter: CGFloat = 25
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(AppModel.self) private var model

    var body: some View {
        let form = RoundedRectangle(cornerRadius: isWhole ? 0 : 18, style: .continuous)
        content
            .padding(.leading, isWhole ? 20 : 18)
            .padding(.trailing, 14)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
            .background { picture }
            .clipShape(form)
            // Lifted from the list it is a card, and has a card's corners.
            .contentShape(.contextMenuPreview, .rect(cornerRadius: isWhole ? 20 : 18, style: .continuous))
            .contextMenu { GalleryMenu(store: store, name: gallery.name, choice: choice) }
            .accessibilityElement(children: .contain)
    }

    private var picture: some View {
        let cover = gallery.covers?.first, piece = cover.flatMap { store.pieces[$0.key] }
        let refs = GalleryCover.refs(cover, piece, can: store.can, isSparing: model.sparesData)
        return Button(action: open) {
            GalleryPicture(refs: refs)
                .overlay { GalleryShade(isWhole: letters.isAccessibilitySize) }
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityLabel([gallery.name, count].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("gallery.\(gallery.name)")
    }

    @ViewBuilder private var content: some View {
        let hang = GalleryHang(store: store, name: gallery.name, choice: choice)
        if letters.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                words(lines: 3)
                hang
            }
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                words(lines: 1)
                Spacer(minLength: 0)
                hang
            }
        }
    }

    /// The button behind them says the same, and gets the tap.
    private func words(lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(gallery.name.unbroken)
                .font(.system(size: isWhole ? letter : letter * 0.88, weight: .medium, design: .serif))
                .lineLimit(lines)
                .minimumScaleFactor(0.75)
            if !count.isEmpty { Text(count).font(Styles.second).foregroundStyle(Colors.ink.opacity(0.86)).lineLimit(1) }
        }
        .foregroundStyle(Colors.ink)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var count: String { gallery.count.map { CollectionWall.pieces($0) } ?? "" }
}

/// A band that is still to come.
struct GalleryBlank: View {
    let isWhole: Bool
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: isWhole ? 0 : 18, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .frame(height: height)
            .accessibilityHidden(true)
    }
}
