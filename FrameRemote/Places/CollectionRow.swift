import SwiftUI

/// "On the wall", always in sight above the galleries: what hangs, and after a Hang what hung before. It is the answer to every Hang.
struct CollectionRow: View {
    let store: FrameStore
    /// nil: it is not known yet what hangs.
    let row: CollectionWall.Row?
    let open: () -> Void
    @State private var taps = 0
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.dynamicTypeSize) private var letters

    /// The row scrolls away with the list then, so it may grow.
    private var isLarge: Bool { letters.isAccessibilitySize }

    var body: some View {
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button(action: open) {
                HStack(spacing: 13) {
                    GalleryPicture(refs: refs).frame(width: 29, height: 52).clipShape(.rect(cornerRadius: 5))
                    words
                    Spacer(minLength: 0)
                    if row?.canPutBack != true {
                        Image(systemName: Symbols.next).font(Styles.small).padding(.trailing, 10).opacity(row == nil ? 0 : 1)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .allowsHitTesting(row != nil)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("collection.wall")
            if let row, row.canPutBack {
                GalleryButton(title: Words.putBack) {
                    taps += 1
                    store.putFormerWallBack()
                }
                .fixedSize()
                .pale(store.link)
                .accessibilityLabel("\(Words.putBack). \(row.second)")
                .accessibilityIdentifier("formerWall.putBack")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, isLarge ? 12 : 5)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .onGlass(.rect(cornerRadius: 26, style: .continuous))
        .animation(Motion.words(isReduced), value: row)
        .deaf(after: taps)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            GalleryMark().font(Styles.small)
            if let row {
                Text(row.names).font(Styles.button).lineLimit(isLarge ? 4 : 1)
                if !row.second.isEmpty {
                    Text(row.second).font(.footnote.weight(.medium)).foregroundStyle(Colors.ink.opacity(0.86)).lineLimit(isLarge ? 3 : 1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .foregroundStyle(Colors.ink)
    }

    private var spoken: String {
        guard let row else { return Words.hanging }
        return "\(Words.hanging): \(row.names)" + (row.second.isEmpty ? "" : ", \(row.second)")
    }

    /// The piece that hangs. Its small picture has three dots for each point here.
    private var refs: [PictureRef] {
        guard let current = store.state?.media?.current else { return [] }
        return [.small(current.key, t: PictureRef.stamp(current.mtime ?? store.pieces[current.key]?.mtime))]
    }
}
