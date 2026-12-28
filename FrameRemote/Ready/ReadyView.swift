import Accessibility
import SwiftUI
import UIKit

/// Between the way to a frame and its wall: the frame's picture, and how much of the others is here. Everything stands where the pages
/// before have it.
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
    /// Not 1: iOS rounds what it scales to whole dots.
    @ScaledMetric(relativeTo: .body) private var hundred: CGFloat = 100

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.columnEdge) private var columnEdge

    var body: some View {
        let page = ready.page
        whole(page)
            .task {
                guard await model.askOn(ready) else { return }
                await ready.run()
                if ready.isDone, !Task.isCancelled { model.goOn(after: ready) }
            }
            .onChange(of: phase == .active && model.sheet == nil, initial: true) { _, isInFront in ready.isInFront = isInFront }
            // The page for the PIN wants to know at once when it is right. After it the link belongs to the pictures again.
            .onChange(of: model.sheet) { if model.sheet == nil { store.pace = .screen } }
            .onAppear { AccessibilityNotification.Announcement("\(page.title). \(page.text)").post() }
            .onChange(of: page.text) { AccessibilityNotification.Announcement(page.text).post() }
            .onChange(of: ReadyWords.quarter(ready.progress.shown)) { _, words in
                if let words { AccessibilityNotification.Announcement(words).post() }
            }
            .onChange(of: page.second) { _, key in
                if let key { AccessibilityNotification.Announcement(key.title).post() }
            }
    }

    // MARK: Where it stands

    private func places(_ page: FindPage) -> FindPlaces? {
        guard let measure, measure.window.size.width > 0 else { return nil }
        let space = WallSpace(size: measure.window.size, safe: measure.safe, column: columnEdge, isLargeText: letters.isAccessibilitySize,
                              letters: hundred / 100, folds: measure.window.folds)
        return FindPlaces.at(space, .frame(page), hasDone: false)
    }

    private func whole(_ page: FindPage) -> some View {
        // Over it, not beside it in a stack, as in FindView.
        Color.clear
            .onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Colors.ground
                    if let places = places(page) { parts(page, places) }
                }
                .ignoresSafeArea()
            }
            .background(Colors.ground)
            .bars([])
            .toolbar(columnEdge == nil ? .hidden : .automatic, for: .navigationBar, .bottomBar)
            .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: What is there

    @ViewBuilder private func parts(_ page: FindPage, _ places: FindPlaces) -> some View {
        if let picture = places.picture { FindSlot(picture: hung, isLooking: false).at(picture, .topLeading) }
        if let list = places.list {
            // With the largest letters one below the other, as high as each needs to be.
            ScrollView {
                VStack(spacing: 20) {
                    words(page, isTight: false)
                    buttons(page)
                }
                .padding(EdgeInsets(top: 12, leading: 20, bottom: 40, trailing: 20))
            }
            .at(list, .topLeading)
        } else {
            words(page, isTight: true).at(places.words, .topLeading)
            buttons(page).at(places.buttons, .bottom)
        }
    }

    /// After a new start of the app the page before is gone, and its picture may be on the phone.
    private var hung: CGImage? {
        if let picture = ready.picture { return picture }
        guard let current = store.state?.media?.current else { return nil }
        return model.pictures.held(.tile(current.key, t: PictureRef.stamp(current.mtime)))?.cgImage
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
        .animation(Motion.words(isReduced), value: page)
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
