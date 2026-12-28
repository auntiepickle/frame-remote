import Accessibility
import SwiftUI
import UIKit

/// Between the way to a frame and its wall: what hangs there now, around it the other pictures as they come, and at the foot how far it is.
struct ReadyView: View {
    let store: FrameStore
    let ready: GettingReady

    var body: some View {
        // The stack is there for the Duo, as on the pages before.
        NavigationStack { ReadySurface(store: store, ready: ready) }
    }
}

private struct ReadySurface: View {
    let store: FrameStore
    let ready: GettingReady
    @State private var measure: WallMeasure?
    /// The words stand where the page before had them, and go to the foot once.
    @State private var hasSettled = false
    /// What the words need in a list.
    @State private var listHeight: CGFloat = 0
    /// Not 1: iOS rounds what it scales to whole dots.
    @ScaledMetric(relativeTo: .body) private var hundred: CGFloat = 100

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.columnEdge) private var columnEdge
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceTransparency) private var isSolid
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let page = ready.page
        whole(page)
            .task { await ready.showWhatIsHere() }
            .task { await settle() }
            .task {
                guard await model.askOn(ready) else { return }
                await ready.run()
                if ready.isDone, !Task.isCancelled { model.goOn(after: ready) }
            }
            .onChange(of: phase == .active && model.sheet == nil, initial: true) { _, isInFront in ready.isInFront = isInFront }
            // The page for the PIN wants to know at once when it is right. After it the link belongs to the pictures again.
            .onChange(of: model.sheet) { if model.sheet == nil { store.pace = .screen } }
            .onAppear { AccessibilityNotification.Announcement("\(page.title). \(ready.spoken)").post() }
            .onChange(of: ready.spoken) { AccessibilityNotification.Announcement(ready.spoken).post() }
            .onChange(of: ReadyWords.quarter(ready.progress.shown)) { _, words in
                if let words { AccessibilityNotification.Announcement(words).post() }
            }
            .onChange(of: page.second) { _, key in
                if let key { AccessibilityNotification.Announcement(key.title).post() }
            }
    }

    // MARK: Where it stands

    private var space: WallSpace? {
        guard let measure, measure.window.size.width > 0 else { return nil }
        return WallSpace(size: measure.window.size, safe: measure.safe, column: columnEdge, isLargeText: letters.isAccessibilitySize,
                         letters: hundred / 100, folds: measure.window.folds)
    }

    private func places(_ page: FindPage, _ space: WallSpace) -> ReadyPlaces {
        var places = ReadyPlaces.at(space, page, scale: scale, listHeight: listHeight)
        if ready.followsQuestion, !hasSettled, !isReduced, places.list == nil {
            let before = FindPlaces.at(space, .frame(page), hasDone: false)
            if before.list == nil {
                places.words = CGRect(origin: before.words.origin, size: places.words.size)
                places.picture = before.picture ?? places.picture
            }
        }
        return places
    }

    /// Not while the one page still gives way to the other: the words would be seen twice.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(Motion.place(isReduced)) { hasSettled = true }
    }

    private func whole(_ page: FindPage) -> some View {
        // Over it, not beside it in a stack, as in FindView.
        Color.clear
            .onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Colors.ground
                    if let space { parts(page, places(page, space), space) }
                }
                .ignoresSafeArea()
            }
            .background(Colors.ground)
            .bars([])
            .toolbar(columnEdge == nil ? .hidden : .automatic, for: .navigationBar, .bottomBar)
            .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: What is there

    @ViewBuilder private func parts(_ page: FindPage, _ places: ReadyPlaces, _ space: WallSpace) -> some View {
        if let picture = places.picture, ready.picture == nil, hangs { light(around: picture, space) }
        ReadyTiles(wall: ready.wall, space: ReadySpace(size: space.size, scale: scale, wall: places.wall, clock: space.safe.top,
                                                       picture: hangs ? settledPicture(page, space) : nil,
                                                       isPlain: isSolid || contrast == .increased))
        #if DEBUG
        if TestArguments().countsEmpty { ReadyTilesMark(wall: ready.wall) }
        #endif
        if let ground = places.ground {
            // Everything below is read or pressed, and stands on plain ground.
            VStack(spacing: 0) {
                LinearGradient(colors: [Colors.ground.opacity(0), Colors.ground], startPoint: .top, endPoint: .bottom)
                    .frame(height: ReadyPlaces.fade)
                Colors.ground
            }
            .at(CGRect(x: 0, y: ground - ReadyPlaces.fade, width: space.size.width, height: space.size.height - ground + ReadyPlaces.fade))
            .allowsHitTesting(false)
            .animation(Motion.place(isReduced), value: ground)
        }
        if let place = places.picture, ready.picture != nil {
            HungPicture(picture: ready.picture).at(place, .topLeading).transition(.opacity.animation(Motion.change(isReduced)))
        }
        if let list = places.list {
            // With the largest letters one below the other, as high as each needs to be.
            ScrollView {
                VStack(spacing: 20) {
                    words(page, isTight: false)
                    buttons(page)
                }
                .padding(EdgeInsets(top: 12, leading: 20, bottom: 40, trailing: 20))
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .at(list, .topLeading)
        } else {
            words(page, isTight: true)
                .at(places.words, .bottomLeading)
                .animation(Motion.place(isReduced), value: places.words)
            buttons(page).at(places.buttons, .bottom)
        }
    }

    /// The tiles leave its place free from the beginning, also while it is on its way there.
    private func settledPicture(_ page: FindPage, _ space: WallSpace) -> CGRect? {
        ReadyPlaces.at(space, page, scale: scale, listHeight: listHeight).picture
    }

    /// Something hangs, or nobody knows yet.
    private var hangs: Bool {
        guard let state = store.state else { return true }
        return ready.picture != nil || state.media?.current != nil
    }

    /// Until the picture is there: an empty wall with a little light on it.
    private func light(around place: CGRect, _ space: WallSpace) -> some View {
        let radius = place.height
        return RadialGradient(stops: [.init(color: .white.opacity(0.1), location: 0), .init(color: .white.opacity(0.045), location: 0.45),
                                      .init(color: .clear, location: 1)],
                              center: .center, startRadius: 0, endRadius: radius)
            .at(CGRect(x: place.midX - radius, y: place.midY - radius, width: 2 * radius, height: 2 * radius))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity.animation(Motion.change(isReduced)))
    }

    private func words(_ page: FindPage, isTight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            FindText(page: page, isTight: isTight)
            ReadyBar(share: ready.progress.shown)
        }
    }

    private func buttons(_ page: FindPage) -> some View {
        VStack(spacing: FindPlaces.gap) {
            if let main = page.main {
                FindButton(title: main.title, isMain: true) { act(main.act) }.transition(.opacity)
            }
            if let second = page.second {
                FindButton(title: second.title, isMain: false) { act(second.act) }.transition(.opacity)
            }
        }
        // Not with every number that runs in the words.
        .animation(Motion.words(isReduced), value: [page.main, page.second])
    }

    // MARK: What a tap does

    private func act(_ act: FindPage.Act) {
        switch act {
        case .open: model.goOn(after: ready, byHand: true)
        case .again: ready.tryAgain()
        case .pin: model.sheet = .pin
        case .settings: if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        case .look, .type, .yes: break      // on the pages before
        }
    }
}

/// What hangs now. A sharper one, or the next piece, fades in over the one before it.
private struct HungPicture: View {
    let picture: CGImage?
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        FindSlot(picture: picture, isLooking: false)
            .overlay {
                if let picture {
                    Color.clear
                        .overlay { Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .id(ObjectIdentifier(picture))
                        .transition(.opacity)
                }
            }
            .animation(Motion.change(isReduced), value: picture.map { ObjectIdentifier($0) })
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .accessibilityIgnoresInvertColors()
    }
}

/// How much is here.
private struct ReadyBar: View {
    let share: Double
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        Capsule()
            .fill(Color.white.opacity(0.14))
            .overlay(alignment: .leading) {
                GeometryReader { place in
                    Capsule()
                        .fill(Colors.ink)
                        .frame(width: max(place.size.height, place.size.width * share))
                }
            }
            .frame(height: 5)
            .animation(isReduced ? nil : .linear(duration: 0.3), value: share)
            .accessibilityElement()
            .accessibilityLabel("Pictures on this phone")
            .accessibilityValue("\(Int(share * 100)) percent")
            .accessibilityIdentifier("ready.progress")
    }
}
