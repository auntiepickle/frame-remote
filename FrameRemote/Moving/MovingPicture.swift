import SwiftUI
import UIKit

/// The clip of a piece over its still, as large as its place. Where there is none, or none may play, there is nothing, and the still is
/// seen. It says nothing to VoiceOver and takes no tap.
struct MovingPicture: View {
    /// A piece, or a cartridge by its key in the list of clips.
    let key: PieceKey?
    /// Which part of the picture's height lies on the same part of the height of its place, where the picture is cut.
    var crop: CGFloat = 0.5
    /// Somebody has opened this very piece.
    var isOpened = false
    /// The still below is not its own.
    var isAlone = false
    /// The still below is the wall's: it has the panel's dots, sometimes in a frame, and the bare cells of a grid would not lie on them.
    var isOverWall = false
    @Environment(AppModel.self) private var model
    @Environment(\.playsClips) private var isInFront

    var body: some View {
        if let key, let entry = model.pictures.moving.list[key], !(entry.isCells && isOverWall) {
            ClipScreen(player: model.player, ref: ClipRef(key: key, version: entry.version), isCells: entry.isCells, crop: crop,
                       isInFront: isInFront, isOpened: isOpened, isAlone: isAlone)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct ClipScreen: UIViewRepresentable {
    let player: ClipPlayer
    let ref: ClipRef
    let isCells: Bool
    let crop: CGFloat
    let isInFront: Bool
    let isOpened: Bool
    let isAlone: Bool

    func makeCoordinator() -> ClipPlayer { player }

    func makeUIView(context: Context) -> ClipView {
        let view = ClipView()
        view.seat = player.seat(view)
        return view
    }

    func updateUIView(_ view: ClipView, context: Context) {
        view.crop = crop
        view.isCells = isCells
        if let seat = view.seat { player.set(seat, ref, isInFront: isInFront, isOpened: isOpened, isAlone: isAlone) }
    }

    static func dismantleUIView(_ view: ClipView, coordinator: ClipPlayer) {
        if let seat = view.seat { coordinator.leave(seat) }
    }
}

/// Shows one picture of a clip after the other. They go straight to the layer: SwiftUI hears nothing of them, and has nothing to do.
final class ClipView: UIView, ClipStage {
    var seat: ClipSeat?
    var crop: CGFloat = 0.5 { didSet { if crop != oldValue { setNeedsLayout() } } }
    var isCells = false { didSet { layer.magnificationFilter = isCells ? .nearest : .linear } }
    private var dots = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityIgnoresInvertColors = true
        alpha = 0
    }

    required init?(coder: NSCoder) { return nil }

    var place: (rect: CGRect, window: CGRect)? {
        guard let window, bounds.width > 0, bounds.height > 0 else { return nil }
        return (rect: convert(bounds, to: nil), window: window.bounds)
    }

    func show(_ picture: CGImage) {
        let isFirst = layer.contents == nil, size = CGSize(width: picture.width, height: picture.height)
        layer.contents = picture
        if size != dots {
            dots = size
            cut()
        }
        // The still may show another moment, so the one becomes the other slowly.
        guard isFirst else { return }
        UIView.animate(withDuration: 0.6, delay: 0, options: [.allowUserInteraction, .curveEaseInOut]) { self.alpha = 1 }
    }

    func clear() {
        layer.removeAllAnimations()
        alpha = 0
        layer.contents = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cut()
    }

    /// As the still below is cut.
    private func cut() {
        // Then iOS keeps it right also while the place grows.
        guard crop != 0.5, dots.width > 0, dots.height > 0, bounds.width > 0, bounds.height > 0 else {
            layer.contentsGravity = .resizeAspectFill
            layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            return
        }
        layer.contentsGravity = .resize
        layer.contentsRect = ClipView.part(of: dots, in: bounds.size, crop: crop)
    }

    /// The part of a picture that is seen when it fills a place: 0 to 1, from the top left.
    static func part(of picture: CGSize, in place: CGSize, crop: CGFloat) -> CGRect {
        let scale = max(place.width / picture.width, place.height / picture.height)
        let width = min(1, place.width / (picture.width * scale)), height = min(1, place.height / (picture.height * scale))
        return CGRect(x: (1 - width) / 2, y: (1 - height) * crop, width: width, height: height)
    }
}

// MARK: Who may play

private struct PlaysClipsKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Nothing covers this page.
    var playsClips: Bool {
        get { self[PlaysClipsKey.self] }
        set { self[PlaysClipsKey.self] = newValue }
    }
}

extension View {
    /// Tells the player what the phone allows, and asks for the list of clips whenever the library was asked for.
    func playsClips(_ store: FrameStore) -> some View { modifier(PlaysClips(store: store)) }
}

private struct PlaysClips: ViewModifier {
    let store: FrameStore
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages

    private struct Now: Equatable {
        var isInFront: Bool
        var isReduced: Bool
        var playsImages: Bool
        var canAsk: Bool
        var sparesData: Bool
    }

    private struct Wish: Equatable {
        var mayAsk: Bool
        var listsAt: Date?
    }

    func body(content: Content) -> some View {
        content.background {
            // Apart, so that nothing else is made anew with it.
            Color.clear
                .onChange(of: now, initial: true) { _, now in
                    model.player.follow {
                        $0.isInFront = now.isInFront
                        $0.isReduced = now.isReduced
                        $0.playsImages = now.playsImages
                        $0.canAsk = now.canAsk
                        $0.sparesData = now.sparesData
                    }
                }
                .task(id: wish) {
                    guard wish.mayAsk else { return }
                    // Just after a start the frame has no list yet.
                    for _ in 0..<5 {
                        if await model.pictures.moving.refresh() { return }
                        guard (try? await Task.sleep(for: .seconds(20))) != nil else { return }
                    }
                }
        }
    }

    private var now: Now {
        var isStill = isReduced
        #if DEBUG
        if TestArguments().isStill { isStill = true }
        #endif
        return Now(isInFront: phase == .active && model.sheet == nil, isReduced: isStill, playsImages: playsImages,
                   canAsk: store.link == .fresh, sparesData: model.sparesData)
    }

    /// In Low Data Mode only when somebody has opened a piece, and the phone knows of no clip at all.
    private var wish: Wish {
        var isOpened = false
        if case .piece? = model.way.last { isOpened = true }
        let isWanted = !model.isConstrained || isOpened && !model.pictures.moving.isKnown
        return Wish(mayAsk: phase == .active && store.link == .fresh && isWanted, listsAt: store.listsAt)
    }
}
