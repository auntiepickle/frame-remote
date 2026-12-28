import SwiftUI
import UIKit

/// Which pictures stand for a piece in a list, or for a gallery over a whole width, from soft to sharp.
enum GalleryCover {
    /// The tile has 169 dots across, where a place in the list has 590 and a band 1206: soft, but a picture. The next one has 540, and only
    /// a frame that makes it small itself is asked for it: from the others the whole file would come.
    static func refs(_ cover: Gallery.Cover?, _ piece: Piece?, can: Set<String>, isSparing: Bool) -> [PictureRef] {
        guard let key = cover?.key ?? piece?.key else { return [] }
        let t = PictureRef.stamp(cover?.t ?? piece?.mtime)
        var refs: [PictureRef] = [.small(key, t: t), .tile(key, t: t)]
        if can.contains("large"), piece?.isPicture == true, !isSparing { refs.append(.page(key, t: t)) }
        return refs
    }
}

/// A picture in a list, as large as its place and cut to it. What the phone has is there at once; the others are asked for only while the
/// view is there, and each is faded over the one before it.
struct GalleryPicture: View {
    /// From soft to sharp. None: there is nothing to be shown, and the field stays quiet.
    let refs: [PictureRef]
    /// A cartridge has a clip of its own, by this key, and no still: the one of `refs` is the arcade's.
    var cartridge: PieceKey? = nil
    /// The last two. The one below is covered, and keeps the field from shining through while the other fades in.
    @State private var layers: [Layer] = []
    @State private var count = 0
    /// Which piece the layers show.
    @State private var shown: PieceKey?
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced

    private struct Layer: Identifiable {
        let id: Int
        let image: UIImage
    }

    private struct Wish: Equatable {
        var refs: [PictureRef]
        var canAsk: Bool
        var asked: Int
    }

    var body: some View {
        let wish = Wish(refs: refs, canAsk: model.store?.link == .fresh, asked: model.pictures.soft.asked)
        Color.clear
            .overlay {
                ZStack {
                    Colors.solid
                    // Before the task below has begun, or the field would flash up.
                    if layers.isEmpty, let image = atHand?.image { Filling(image: image) }
                    ForEach(layers) { layer in
                        Filling(image: layer.image)
                            .zIndex(Double(layer.id))
                            .transition(AnyTransition.asymmetric(insertion: .opacity, removal: .identity))
                    }
                    MovingPicture(key: cartridge ?? refs.first?.piece, crop: Filling.crop, isAlone: cartridge != nil)
                        .zIndex(1_000_000)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .accessibilityIgnoresInvertColors()
            #if DEBUG
            .onAppear {
                if let first = refs.first, layers.isEmpty, atHand == nil { EmptyTiles.shared.saw(first) }
            }
            #endif
            .task(id: wish) { await load(wish) }
            // iOS keeps the views of a long list. Their pictures stay in the store's memory, which has a limit, or in the phone's folder.
            .onDisappear { layers = [] }
    }

    /// The best one in memory. The soft one of the pack counts as the first of `refs`.
    private var atHand: (index: Int, image: UIImage)? {
        let pictures = model.pictures
        let isThere = refs.first.flatMap { pictures.softened($0) }
        for index in refs.indices.reversed() {
            guard let image = pictures.exact(refs[index]) else { continue }
            // A card that says "being drawn" is no better than a soft picture.
            if isThere != nil, pictures.pendingFor(refs[index]) != nil { continue }
            return (index: index, image: image)
        }
        return isThere.map { (index: 0, image: $0) }
    }

    private func load(_ wish: Wish) async {
        let refs = wish.refs, pictures = model.pictures
        guard !refs.isEmpty else {
            layers = []
            return
        }
        var best = -1
        let isSame = !layers.isEmpty && shown == refs[0].piece
        shown = refs[0].piece
        if let held = atHand {
            best = held.index
            // What is shown of this piece already is no softer than the soft one.
            if !isSame || held.index > 0 { show(held.image, isFaded: false) }
        }
        // The phone may have a sharper one in its folder. It is there within a moment, and takes the place unseen.
        for index in refs.indices.reversed() where index > best || best == 0 && pictures.exact(refs[index]) == nil {
            guard let image = await pictures.kept(refs[index]) else { continue }
            if Task.isCancelled { return }
            if pictures.pendingFor(refs[index]) != nil, best >= 0 { continue }
            show(image, isFaded: false)
            best = index
            break
        }
        guard wish.canAsk else { return }
        let isSoft = pictures.softened(refs[0]) != nil
        // The one that is here may be out of date, or stand for one that is still being drawn: the store knows, and answers at once if not.
        // The small one is passed over where there is a soft one: the tile comes as soon.
        for index in refs.indices where index >= best && !(isSoft && index == 0 && refs.count > 1) {
            // The sharp one is seven times as heavy: only for those at which the list stands still.
            if case .page = refs[index], index > best, (try? await Task.sleep(for: .milliseconds(600))) == nil { return }
            let image = try? await pictures.load(refs[index], isUrgent: true)
            if Task.isCancelled { return }
            guard let image else { continue }
            best = index
            if !isSoft || pictures.pendingFor(refs[index]) == nil { show(image) }
        }
        for _ in 0..<8 {
            guard best >= 0, let wait = pictures.pendingFor(refs[best]) else { return }
            guard (try? await Task.sleep(for: .seconds(max(1, wait)))) != nil else { return }
            let image = try? await pictures.load(refs[best], isUrgent: true)
            if Task.isCancelled { return }
            if let image, !isSoft || pictures.pendingFor(refs[best]) == nil { show(image) }
        }
    }

    private func show(_ image: UIImage, isFaded: Bool = true) {
        guard layers.last?.image !== image else { return }
        if isFaded, layers.isEmpty, let soft = refs.first.flatMap({ model.pictures.softened($0) }) {
            // It came while this one was on its way, and is on the screen.
            count += 1
            layers = [Layer(id: count, image: soft)]
        }
        count += 1
        let new = Array(layers.suffix(1)) + [Layer(id: count, image: image)]
        if isFaded { withAnimation(Motion.words(isReduced)) { layers = new } } else { layers = new }
    }
}

/// Fills its place. What is cut goes more from below than from above: there mostly is less to be seen.
private struct Filling: View {
    let image: UIImage
    static let crop: CGFloat = 0.37

    var body: some View {
        Color.clear
            .overlay(alignment: Alignment(horizontal: .center, vertical: .crop)) {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
            }
            .clipped()
    }
}

private extension VerticalAlignment {
    /// The same part of the picture's height lies on the same part of the height of its place.
    struct Crop: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context.height * Filling.crop }
    }

    static let crop = VerticalAlignment(Crop.self)
}
