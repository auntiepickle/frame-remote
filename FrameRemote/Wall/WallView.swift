import SwiftUI

/// The picture on the wall, and what can be done with it.
struct WallView: View {
    let store: FrameStore

    var body: some View {
        // The stack is there for the Duo, whose column takes the buttons of a stack's bar and no others.
        NavigationStack { WallSurface(store: store) }
    }
}

/// The window and iOS's margins around it, in whole points.
struct WallMeasure: Equatable, Sendable {
    var window: Window
    var safe: EdgeInsets

    /// Of a view that keeps to the safe area.
    init(_ place: GeometryProxy) {
        let around = place.safeAreaInsets
        safe = EdgeInsets(top: around.top.rounded(), leading: around.leading.rounded(), bottom: around.bottom.rounded(),
                          trailing: around.trailing.rounded())
        let size = CGSize(width: place.size.width + around.leading + around.trailing,
                          height: place.size.height + around.top + around.bottom)
        let folds = place.folds.map { Fold(frame: $0.frame.offsetBy(dx: around.leading, dy: around.top), isActive: $0.isActive) }
        window = Window(size: size, folds: folds).rounded
    }
}

struct WallSurface: View {
    let store: FrameStore
    @State var screen = WallScreen()
    @State var isTouched = false
    @State private var measure: WallMeasure?
    /// Not 1: iOS rounds what it scales to whole dots.
    @ScaledMetric(relativeTo: .subheadline) private var hundred: CGFloat = 100

    @Environment(AppModel.self) var model
    @Environment(\.accessibilityReduceMotion) var isReduced
    @Environment(\.accessibilityVoiceOverEnabled) var isSpoken
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.scenePhase) var phase
    @Environment(\.openURL) var openURL
    /// Where the arrows and the round buttons stand hangs on this alone.
    @Environment(\.columnEdge) private var columnEdge

    var body: some View {
        let places = self.places
        work(whole(places), isInSight: places.map { !hidesWall($0) } ?? false)
            .onChange(of: isSpoken, initial: true) {
                // What cannot be seen cannot be found by a tap on the picture.
                if isSpoken { isTouched = true }
            }
    }

    private func whole(_ places: WallPlaces?) -> some View {
        let isAlone = places?.canRest == true && !isTouched && !isOpen
        return ZStack {
            // Behind everything, and nothing on the screen changes its size.
            Color.clear.onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            ZStack(alignment: .topLeading) {
                WallGround(light: screen.light, isOff: isOff, isLost: isLost)
                if let places { parts(places) }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .statusBarHidden(isAlone && columnEdge == nil)
        .persistentSystemOverlays(isAlone ? .hidden : .automatic)
        .bars(columnEdge == nil ? [] : columnItems(places))
        .toolbar(columnEdge == nil ? .hidden : .automatic, for: .navigationBar, .bottomBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var places: WallPlaces? {
        guard let measure, measure.window.size.width > 0 else { return nil }
        let space = WallSpace(size: measure.window.size, safe: measure.safe, column: columnEdge, isLargeText: letters.isAccessibilitySize,
                              letters: hundred / 100, folds: measure.window.folds)
        return WallPlaces.at(space, isTouched ? .touched : screen.isWhole && !isOff ? .whole : .rest)
    }

    // MARK: Where one is

    /// Collection, Games or Frame.
    private var isOpen: Bool { model.tab != .wall }

    private func hidesWall(_ places: WallPlaces) -> Bool { isOpen && places.page == places.content }

    /// A page stands where this would be. Where it covers the whole window, everything stays below it.
    private func isTaken(_ place: CGRect, _ places: WallPlaces) -> Bool {
        isOpen && !hidesWall(places) && place.intersects(places.page)
    }

    private func touch(_ isTouched: Bool) {
        withAnimation(Motion.place(isReduced)) { self.isTouched = isTouched }
    }

    /// A second tap on the open one closes it.
    private func go(_ place: AppTab) {
        withAnimation(Motion.place(isReduced)) { model.tab = model.tab == place ? .wall : place }
    }

    // MARK: What is there

    @ViewBuilder private func parts(_ places: WallPlaces) -> some View {
        let line = WallWords.line(now), isHidden = hidesWall(places)
        Group {
            pictures(places)
            words(places, line)
        }
        .accessibilityHidden(isHidden)
        if isOpen { page(places) }
        GlassTogether(spacing: 4) {
            WallRow(places: [.collection, .games, .frame], open: model.tab, deeds: deeds,
                    hasArrows: columnEdge == nil && !isHidden) { go($0) }
        }
        .at(places.row)
    }

    @ViewBuilder private func pictures(_ places: WallPlaces) -> some View {
        let isBehind = screen.isWaiting || screen.coming != nil
        WallPicture(image: screen.image, isOff: isOff, isLost: isLost, isBehind: isBehind && !isOff,
                    isFree: places.wall != places.content && !isOff,
                    isAwaited: store.link == .asking || (store.link == .fresh && screen.piece != nil))
            .onTapGesture { if places.canRest { touch(!isTouched) } }
            .accessibilityElement()
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(places.canRest ? [.isImage, .isButton] : .isImage)
            .accessibilityHint(!places.canRest ? "" : isTouched ? "Fills the screen" : "Shows what you can do")
            // Not by a tap in its middle: the button that turns the screen on stands there.
            .accessibilityAction { if places.canRest { touch(!isTouched) } }
            .accessibilityIdentifier("wall.picture")
            .at(places.wall)
        if isOff {
            TurnOn(reason: places.canRest && !isTouched ? WallWords.off(now) : nil, isSmall: places.wall.width < 200) {
                store.setScreen(true)
            }
            .at(places.wall)
            .transition(fading)
        }
        if let held = screen.comingImage {
            let place = screen.isSettling ? places.wall : places.held
            HeldPicture(image: held, radius: screen.isSettling ? 0 : places.wall == places.content ? 18 : places.held.width * 0.055)
                .at(place)
                .transition(isReduced ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.94)))
        }
        if screen.isWaiting, !isLost {
            RunningLine().at(places.running).transition(fading)
        }
    }

    /// The picture's name for VoiceOver.
    private var spoken: String {
        guard let piece = screen.piece else { return "The wall" }
        return piece.second.isEmpty ? piece.title : "\(piece.title), \(piece.second)"
    }

    @ViewBuilder private func words(_ places: WallPlaces, _ line: WallLine?) -> some View {
        let piece = screen.coming ?? screen.piece
        if let small = places.small, let piece, line?.short == nil {
            SmallLine(title: piece.title, time: WallWords.small(now)).at(small).transition(fading)
        }
        if let label = places.label, !isTaken(label, places) {
            WallLabel(piece: piece, line: line, isTight: places.isTight) { act($0) }.at(label).transition(fading)
        }
        GlassTogether(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                if let actions = places.actions, !isTaken(actions, places) {
                    WallActions(deeds: deeds).at(actions).transition(fading)
                }
                if let list = places.list, !isTaken(list, places) {
                    WallList(piece: piece, line: line, deeds: deeds) { act($0) }.at(list).transition(fading)
                }
                if let fill = places.fill {
                    RoundButton("Fill the screen", Symbols.whole, size: 44) { touch(false) }
                        .accessibilityIdentifier("wall.fill")
                        .at(fill)
                        .transition(fading)
                }
                if let capsule = places.capsule, let line, let short = line.short {
                    WallCapsule(line: line, text: short) { act($0) }.at(capsule).transition(fading)
                }
            }
        }
    }

    private func page(_ places: WallPlaces) -> some View {
        let isWhole = hidesWall(places)
        return PlacePage(place: model.tab, isWhole: isWhole, top: isWhole ? max(20, measure?.safe.top ?? 0) : 0,
                         foot: max(0, places.page.maxY - places.row.minY + 8), hasDone: columnEdge == nil) { go(.wall) }
            .at(places.page)
            .transition(isReduced ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .move(edge: .bottom)))
    }

    private var fading: AnyTransition { .opacity.animation(Motion.words(isReduced)) }

    /// The Duo's column: from the top the way back, at the foot the two arrows.
    private func columnItems(_ places: WallPlaces?) -> [BarItem] {
        guard let places else { return [] }
        var items: [BarItem] = []
        if isOpen {
            items.append(BarItem(title: Words.done, symbol: Symbols.done, place: .leading) { go(.wall) })
        } else if places.canRest, isTouched {
            items.append(BarItem(title: "Fill the screen", symbol: Symbols.whole, place: .pinned) { touch(false) })
        }
        if hidesWall(places) { return items }
        let deeds = self.deeds
        return items + [
            BarItem(title: Words.previous, symbol: Symbols.previous, isEnabled: deeds.canGoBack || deeds.isLost, act: deeds.previous),
            BarItem(title: Words.next, symbol: Symbols.next, isImportant: true, act: deeds.next)
        ]
    }
}

private extension View {
    /// From the upper left corner of the window.
    func at(_ place: CGRect) -> some View {
        frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
    }
}
