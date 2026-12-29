import Accessibility
import SwiftUI
import UIKit

/// The way to a frame. It fills the window at the first start, and covers the wall when somebody adds or looks for another one.
struct FindView: View {
    /// One more, beside those that are known.
    var isAnother = false

    var body: some View {
        // The stack is there for the Duo, whose column takes the buttons of a stack's bar and no others.
        NavigationStack { FindSurface(isAnother: isAnother) }
    }
}

private struct FindSurface: View {
    @State private var work: FindWork
    @State private var measure: WallMeasure?
    /// What iOS keeps free at the lower edge, with the keyboard.
    @State private var lower: CGFloat = 0
    @FocusState private var isTyping: Bool
    /// Not 1: iOS rounds what it scales to whole dots.
    @ScaledMetric(relativeTo: .body) private var hundred: CGFloat = 100

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.columnEdge) private var columnEdge

    init(isAnother: Bool) { _work = State(initialValue: FindWork(isAnother: isAnother)) }

    var body: some View {
        whole
            .task(id: work.flow.search) { await work.run() }
            // iOS's question for the home network lies over the app, and nothing counts below it.
            .onChange(of: phase, initial: true) { work.isInFront = phase == .active }
            .onChange(of: page) { AccessibilityNotification.Announcement(spoken).post() }
            .onChange(of: line) {
                if let line { AccessibilityNotification.Announcement(line).post() }
            }
    }

    // MARK: What is said

    private var page: FindPage {
        FindWords.page(work.flow, isFirst: !hasDone, device: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
    }
    private var line: String? { FindWords.line(work.flow) }
    private var spoken: String { ([page.title] + page.points + [page.text]).joined(separator: " ") }
    private var isAddress: Bool { work.flow.step == .typing }
    /// At the first start there is nothing to go back to.
    private var hasDone: Bool { model.store != nil }

    // MARK: Where it stands

    private var keyboard: CGFloat {
        guard isAddress, let measure, lower > measure.safe.bottom + 1 else { return 0 }
        return lower
    }

    private var places: FindPlaces? {
        guard let measure, measure.window.size.width > 0 else { return nil }
        let space = WallSpace(size: measure.window.size, safe: measure.safe, column: columnEdge, isLargeText: letters.isAccessibilitySize,
                              letters: hundred / 100, folds: measure.window.folds)
        return FindPlaces.at(space, isAddress ? .address : .frame(page), hasDone: hasDone, keyboard: keyboard)
    }

    private var whole: some View {
        // What stands on the screen lies over it, not beside it in a stack: a part as high as the window would change the measure
        // from which its own place comes, and the row would end below the edge.
        Color.clear
            .onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Colors.ground.onTapGesture { isTyping = false }.accessibilityHidden(true)
                    if let places { parts(places) }
                }
                .animation(Motion.place(isReduced), value: places)
                .ignoresSafeArea()
            }
        // Behind everything, up to each edge: with a list in front the ground above ended at the home bar.
        .background(Colors.ground)
        .ignoresSafeArea(.keyboard)
        .background {
            Color.clear.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom.rounded() } action: { lower = $0 }
        }
        .bars(columnEdge == nil || !hasDone ? [] : [BarItem(title: Words.done, symbol: Symbols.done, place: .leading) { leave() }])
        .toolbar(columnEdge == nil ? .hidden : .automatic, for: .navigationBar, .bottomBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: What is there

    @ViewBuilder private func parts(_ places: FindPlaces) -> some View {
        if let picture = places.picture {
            FindSlot(picture: work.picture, isLooking: work.flow.step == .looking).at(picture, .topLeading).transition(.opacity)
        }
        if let list = places.list {
            ScrollView { all }.at(list, .topLeading)
        } else {
            FindText(page: page, hasPoints: !places.isWithoutPoints)
                .at(places.words, .topLeading)
                .opacity(places.isWithoutTitle ? 0 : 1)
                .id(page.title)
                .transition(fading)
            if let entry = places.entry { field.at(entry, .topLeading).transition(fading) }
            buttons
                .at(places.buttons, .bottom)
                .opacity(places.buttons.height > 0 ? 1 : 0)
                .accessibilityHidden(places.buttons.height == 0)
                .id(page.title)
                .transition(fading)
        }
        if let done = places.done {
            RoundButton(Words.done, Symbols.done, size: 44) { leave() }.at(done, .topLeading)
        }
    }

    /// With the largest letters one below the other, as high as each needs to be.
    private var all: some View {
        VStack(spacing: 20) {
            FindText(page: page, isTight: false)
            if isAddress { field }
            buttons
        }
        .padding(EdgeInsets(top: 12, leading: 20, bottom: 40, trailing: 20))
    }

    private var field: some View {
        VStack(spacing: FindPlaces.gap) {
            TextField("Address", text: $work.flow.typed, prompt: Text(verbatim: "192.168.1.20").foregroundStyle(Colors.faint))
                .font(Styles.row)
                .foregroundStyle(Colors.ink)
                // Digits and dots come first there, and letters are one tap away.
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($isTyping)
                .onSubmit { connect() }
                .padding(.horizontal, 18)
                .frame(minHeight: FindPlaces.field)
                .background(Colors.fill, in: .rect(cornerRadius: 25, style: .continuous))
                .accessibilityIdentifier("find.address")
            FindButton(title: "Connect", isMain: true) { connect() }
            FindLine(text: line, isWaiting: work.flow.isAsking)
        }
    }

    private var buttons: some View {
        VStack(spacing: FindPlaces.gap) {
            if let main = page.main { FindButton(title: main.title, isMain: true) { act(main.act) } }
            if let second = page.second { FindButton(title: second.title, isMain: false) { act(second.act) } }
        }
    }

    private var fading: AnyTransition { .opacity.animation(Motion.words(isReduced)) }

    // MARK: What a tap does

    private func act(_ act: FindPage.Act) {
        switch act {
        case .look:
            isTyping = false
            work.flow.look()
        case .type:
            work.flow.type()
        case .yes:
            Task { await work.take(model) }
        case .settings:
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        case .open, .again, .pin: break     // on the page after this
        }
    }

    private func connect() {
        // What comes of it stands below the field.
        isTyping = false
        work.flow.connect()
    }

    private func leave() {
        isTyping = false
        model.sheet = nil
    }
}
