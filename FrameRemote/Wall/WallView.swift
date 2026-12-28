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
    /// The last tap on the picture.
    @State private var steppedAt = Date.distantPast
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
        work(whole(places), isInSight: places.map { !isCovered($0) } ?? false)
            .onChange(of: isSpoken, initial: true) {
                // What cannot be seen cannot be found by a tap on the picture.
                if isSpoken { isTouched = true }
            }
            .onChange(of: places.map { $0.page != $0.content } ?? false, initial: true) { _, isBeside in model.pagesStandBeside = isBeside }
            .onChange(of: canTell(places), initial: true) { _, isNow in
                guard isNow else { return }
                model.hasToLearn = false
                screen.say(.tip)
            }
    }

    /// Whether the picture lies there cut and quiet for the first time, and somebody can be told how to see all of it.
    private func canTell(_ places: WallPlaces?) -> Bool {
        guard model.hasToLearn, let places, places.canRest, places.wall == places.content else { return false }
        return !isTouched && !isOpen && !isOff && model.sheet == nil && store.link == .fresh && screen.image != nil
    }

    private func whole(_ places: WallPlaces?) -> some View {
        let isAlone = places?.canRest == true && !isTouched && !isOpen
        // What stands on the screen lies over it, not beside it in a stack: a part as high as the window would change the measure
        // from which its own place comes, and the row would end below the edge.
        return Color.clear
            .onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    WallGround(light: screen.light, isOff: isOff, isLost: isLost)
                    if let places { parts(places) }
                }
                .animation(Motion.place(isReduced), value: model.way)
                // It grows for a line above its list, and when a piece comes back from Storage.
                .animation(Motion.place(isReduced), value: panel)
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
        if let panel { return WallPlaces.at(space, .panel(panel)) }
        return WallPlaces.at(space, isTouched ? .touched : screen.isWhole && !isOff ? .whole : .rest)
    }

    /// How the panel stands that is open, if one is.
    private var panel: Panel? {
        guard let place = model.way.last, var panel = place.panel else { return nil }
        if let viewed, isStored(viewed) { panel = .stored }
        // What has to be said takes nothing from the list below it.
        if WallWords.line(now)?.short != nil { panel.height += Panel.line }
        // Nor does the wheel of a time that is open.
        if place == .frame, NightWork.of(store).choice != nil { panel.height += NightTimes.wheelHeight }
        return panel
    }

    /// Its panel offers nothing but the way back from Storage.
    private func isStored(_ key: PieceKey) -> Bool {
        let now = WallNow(link: store.link, state: store.state, stateAt: store.stateAt, going: store.going)
        return PieceStep.of(key, store.pieces[key], now, isOff: isOff) == .putBack
    }

    // MARK: Where one is

    private var isOpen: Bool { !model.way.isEmpty }

    private func way(_ places: WallPlaces) -> [Place] { Place.shown(model.way, hasPlaceForPage: places.hasPlaceForPage) }

    /// The button of the row that is on.
    private func first(_ places: WallPlaces) -> Place? {
        if let first = model.way.first, Place.first.contains(first) { return first }
        return way(places).first
    }

    /// Whether the last page is to be seen: a panel takes its place where there is no room for both.
    private func hasPage(_ places: WallPlaces) -> Bool {
        guard way(places).contains(where: { $0.panel == nil }) else { return false }
        return places.panel.map { !$0.intersects(places.page) } ?? true
    }

    /// A page has the whole window.
    private func isCovered(_ places: WallPlaces) -> Bool { hasPage(places) && places.page == places.content }

    /// A page or a panel stands where this would be. Below a page that covers the window everything stays as it is.
    private func isTaken(_ place: CGRect, _ places: WallPlaces) -> Bool {
        if isCovered(places) { return false }
        return (hasPage(places) && place.intersects(places.page)) || places.panel.map { place.intersects($0) } == true
    }

    /// The picture steps back, or fills the screen again.
    private func touch(_ isTouched: Bool) {
        model.hasToLearn = false
        if screen.answer?.kind == .tip { screen.forgetAnswer() }
        withAnimation(Motion.place(isReduced)) { self.isTouched = isTouched }
    }

    /// Whatever is open goes, and the picture has the screen.
    private func fill() {
        model.goToWall()
        touch(false)
    }

    // MARK: What is there

    /// What lies over what. Named for every part: without it iOS puts what leaves behind all the rest, and it is gone at once.
    private enum Layer {
        static let picture = 1.0, turnOn = 2.0, held = 3.0, running = 4.0, words = 5.0, page = 10.0, panel = 20.0, row = 30.0, said = 31.0
    }

    @ViewBuilder private func parts(_ places: WallPlaces) -> some View {
        let line = WallWords.line(now), isHidden = isCovered(places)
        Group {
            pictures(places)
            words(places, line)
        }
        .accessibilityHidden(isHidden)
        let isSaid = hasMessage(line, places)
        pages(places, hasMessage: isSaid)
        GlassTogether(spacing: 4) {
            WallRow(places: Place.first, open: first(places), deeds: deeds(for: screen.piece),
                    hasRoomForArrows: columnEdge == nil, hasArrows: !isHidden) { model.go(to: $0) }
        }
        // Read after everything that stands above it, also after a page that lies below it.
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(-1)
        .at(places.row)
        .zIndex(Layer.row)
        if isSaid, let line, let short = line.short { said(line, short, places) }
        if let place = model.way.last, let panel = places.panel {
            let piece = viewed.map { viewedPiece($0) }
            PlacePanel(store: store, place: place, piece: piece, line: line, deeds: deeds(for: piece), act: { act($0) },
                       back: { model.back() }, done: { model.goToWall() })
                .at(panel)
                .transition(isReduced ? AnyTransition.opacity.animation(Motion.words(true))
                    : AnyTransition.opacity.combined(with: .scale(scale: 0.92, anchor: .of(panel, .bottom))))
                .zIndex(Layer.panel)
        }
    }

    /// The one whose panel is open, by the name that it has on its page.
    private func viewedPiece(_ key: PieceKey) -> WallPiece {
        if let piece = screen.piece, piece.key == key { return piece }
        return WallWords.piece(key, title: nil, store.pieces[key])
    }

    @ViewBuilder private func pictures(_ places: WallPlaces) -> some View {
        let isBehind = screen.isWaiting || screen.coming != nil
        WallPicture(image: screen.image, isOff: isOff, isLost: isLost, isBehind: isBehind && !isOff,
                    isFree: places.wall != places.content && !isOff,
                    isAwaited: store.link == .asking || (store.link == .fresh && screen.piece != nil))
            .onTapGesture { step(places) }
            .accessibilityElement()
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(places.canRest ? [.isImage, .isButton] : .isImage)
            .accessibilityHint(!places.canRest ? "" : isTouched || isOpen ? "Fills the screen" : "Shows all of it, and what you can do")
            // Not by a tap in its middle: the button that turns the screen on stands there.
            .accessibilityAction { step(places) }
            .accessibilityIdentifier("wall.picture")
            .at(places.wall)
            .zIndex(Layer.picture)
        if isOff {
            TurnOn(reason: places.capsule != nil ? WallWords.off(now) : nil, isSmall: places.wall.width < 200) {
                store.setScreen(true)
            }
            .at(places.wall)
            .transition(fading)
            .zIndex(Layer.turnOn)
        }
        if let held = screen.comingImage {
            let place = screen.isSettling ? places.wall : places.held
            HeldPicture(image: held, radius: screen.isSettling ? 0 : places.wall == places.content ? 18 : places.held.width * 0.055)
                .at(place)
                .transition(isReduced ? AnyTransition.opacity
                    : AnyTransition.opacity.combined(with: .scale(scale: 0.94, anchor: .of(place, .center))))
                .zIndex(Layer.held)
        }
        if screen.isWaiting, !isLost, !isCovered(places) {
            RunningLine().at(places.running).transition(fading).zIndex(Layer.running)
        }
    }

    /// A tap on the picture.
    private func step(_ places: WallPlaces) {
        // The second half of a double tap would undo the first.
        guard places.canRest, steppedAt.timeIntervalSinceNow < -0.35 else { return }
        steppedAt = Date()
        if isOpen { fill() } else { touch(!isTouched) }
    }

    /// The picture's name for VoiceOver.
    private var spoken: String {
        guard let piece = screen.piece else { return "The wall" }
        return piece.second.isEmpty ? piece.title : "\(piece.title), \(piece.second)"
    }

    @ViewBuilder private func words(_ places: WallPlaces, _ line: WallLine?) -> some View {
        let piece = screen.coming ?? screen.piece
        if let small = places.small, let piece, line?.short == nil {
            SmallLine(title: piece.title, time: WallWords.small(now)).at(small).transition(fading).zIndex(Layer.words)
        }
        if let label = places.label, !isTaken(label, places) {
            WallLabel(piece: piece, line: line, isTight: places.isTight, open: places.details == nil ? opening(piece) : nil) { act($0) }
                .at(label)
                .transition(Motion.besidePicture(isReduced))
                .zIndex(Layer.words)
        }
        if let details = places.details, let piece, !isTaken(details, places) {
            WallDetails(store: store, piece: piece).at(details).transition(Motion.besidePicture(isReduced)).zIndex(Layer.words)
        }
        // Each on its own glass and not in a container as large as the window: iOS then took the one button in it for as large as that, and
        // nothing below could be pressed.
        if let actions = places.actions, !isTaken(actions, places) {
            WallActions(deeds: deeds(for: screen.piece)).at(actions).transition(Motion.besidePicture(isReduced)).zIndex(Layer.words)
        }
        if let list = places.list, !isTaken(list, places) {
            WallList(piece: piece, line: line, deeds: deeds(for: screen.piece), open: opening(piece)) { act($0) }
                .at(list)
                .transition(Motion.besidePicture(isReduced))
                .zIndex(Layer.words)
        }
        if let corner = places.fill {
            RoundButton("Fill the screen", Symbols.whole, size: 44) { fill() }
                .accessibilityIdentifier("wall.fill")
                .at(corner)
                .transition(fading)
                .zIndex(Layer.words)
        }
        if let capsule = places.capsule, let line, let short = line.short {
            WallCapsule(line: line, text: short) { act($0) }.at(capsule).transition(fading).zIndex(Layer.words)
        }
    }

    /// The panel of the piece whose name is shown, also when it is only on its way.
    private func opening(_ piece: WallPiece?) -> (() -> Void)? {
        guard let piece else { return nil }
        return { model.open(.piece(piece.key)) }
    }

    /// The pages lie over each other, and each stays as it was left while another is in front.
    @ViewBuilder private func pages(_ places: WallPlaces, hasMessage: Bool) -> some View {
        let open = way(places).enumerated().filter { $0.element.panel == nil }.map { OpenPage(at: $0.offset, place: $0.element) }
        let isShown = hasPage(places), isWhole = places.page == places.content
        let top: CGFloat = isWhole ? max(20, measure?.safe.top ?? 0) : 0
        // Over a page that covers the window the capsule stands between the list and the row.
        let isAboveCapsule = isWhole && hasMessage
        let foot: CGFloat = places.hasPlaceForPage ? 28
            : max(0, places.page.maxY - (isAboveCapsule ? places.message : places.row).minY + 8)
        let band: CGFloat = isWhole ? 130 : places.hasPlaceForPage ? 150 : 132
        let hasDone = !places.hasPlaceForPage || open.first?.place != .collection
        ForEach(open) { page in
            let isFront = isShown && page == open.last
            PlacePage(store: store, place: page.place, isWhole: isWhole, width: places.page.width,
                      top: top, foot: foot, hasMessage: isAboveCapsule, isFront: isFront, isFirst: page == open.first,
                      hasButtons: columnEdge == nil, hasDone: hasDone, band: band,
                      back: { model.back() }, done: { model.goToWall() })
                .at(places.page)
                .opacity(isFront ? 1 : 0)
                .animation(light(isFront: isFront, isShown: isShown, isWhole: isWhole), value: isFront)
                .allowsHitTesting(isFront)
                // Nothing of a page that lies below another is there, neither for VoiceOver nor for a test.
                .accessibilityElement(children: isFront ? .contain : .ignore)
                .accessibilityHidden(!isFront)
                // What lies deeper in a place comes from the right, as everywhere in iOS.
                .transition(arriving(from: page == open.first ? .bottom : .trailing, isWhole: isWhole))
                .zIndex(Layer.page + Double(page.at))
        }
    }

    /// Whether something has to be said over a page, where neither label nor capsule is to be seen. A panel says it by itself.
    private func hasMessage(_ line: WallLine?, _ places: WallPlaces) -> Bool {
        guard line?.short != nil, places.panel == nil, hasPage(places) else { return false }
        let hasNoLabel = (places.label ?? places.list).map { isTaken($0, places) } ?? true
        guard hasNoLabel || isCovered(places) else { return false }
        return way(places).last != .games || !WallWords.isSaidByGames(now, store.going) { key in
            store.pieces[key].map { $0.isGame && !$0.holdsCartridges } == true
        }
    }

    private func said(_ line: WallLine, _ short: String, _ places: WallPlaces) -> some View {
        GlassTogether(spacing: 4) {
            WallCapsule(line: line, text: short) { act($0) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .at(places.message)
        .transition(fading)
        .zIndex(Layer.said)
    }

    private var fading: AnyTransition { .opacity.animation(Motion.words(isReduced)) }
    private func arriving(from edge: Edge, isWhole: Bool) -> AnyTransition {
        // With "Reduce Motion" the change of place has no time of its own, so the light brings one along.
        if isReduced { return .opacity.animation(Motion.words(true)) }
        // One that covers the window is solid from the first moment: nothing shows through it.
        return isWhole ? .move(edge: edge) : .opacity.combined(with: .move(edge: edge))
    }

    /// How a page goes when another one or a panel comes, and how it is there again.
    private func light(isFront: Bool, isShown: Bool, isWhole: Bool) -> Animation? {
        if isReduced { return Motion.words(true) }
        // A panel takes its place.
        if !isShown { return Motion.words(false) }
        guard isWhole else { return Motion.place(false) }
        return isFront ? nil : Motion.covered
    }

    /// The Duo's column: from the top the way back, at the foot the two arrows.
    private func columnItems(_ places: WallPlaces?) -> [BarItem] {
        guard let places else { return [] }
        var items: [BarItem] = []
        if hasPage(places), !model.way.isEmpty {
            items.append(BarItem(title: Words.done, symbol: Symbols.done, place: .leading) { model.goToWall() })
            if model.way.count > 1 {
                items.append(BarItem(title: Words.back, symbol: Symbols.previous, place: .pinned) { model.back() })
            }
        } else if places.canRest, isTouched || isOpen {
            items.append(BarItem(title: "Fill the screen", symbol: Symbols.whole, place: .pinned) { fill() })
        }
        if isCovered(places) { return items }
        let deeds = self.deeds(for: screen.piece)
        return items + [
            BarItem(title: Words.previous, symbol: Symbols.previous, isEnabled: !deeds.hasNothingBefore, act: deeds.previous),
            BarItem(title: Words.next, symbol: Symbols.next, isImportant: true, act: deeds.next)
        ]
    }
}

/// The same place can be open twice, one far behind the other. The first page is always the same one: from the Collection to the Games only
/// what stands on it changes, and the wall does not flash up in between.
private struct OpenPage: Identifiable, Hashable {
    let at: Int
    let place: Place
    var id: Self? { at == 0 ? nil : self }
}
