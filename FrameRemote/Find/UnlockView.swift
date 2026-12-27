import Accessibility
import SwiftUI

/// Asks for the frame's PIN, over the wall. What was wanted before goes on by itself once the PIN is right.
struct UnlockView: View {
    let store: FrameStore

    var body: some View {
        // The stack is there for the Duo, whose column takes the buttons of a stack's bar and no others.
        NavigationStack { UnlockSurface(store: store) }
    }
}

private struct UnlockSurface: View {
    let store: FrameStore
    @State private var entry = PinEntry()
    @State private var measure: WallMeasure?
    @State private var isHelpOpen = false
    /// Not 1: iOS rounds what it scales to whole dots.
    @ScaledMetric(relativeTo: .body) private var hundred: CGFloat = 100

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.columnEdge) private var columnEdge

    var body: some View {
        whole
            .task(id: entry.asked) { await tryIt() }
            .onChange(of: store.link) {
                // Somebody has taken the PIN away on the frame.
                if store.link == .fresh { close() }
            }
            .task {
                // The wall may have stopped asking for the state when this covered it, and only the state says that the PIN is gone.
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { store.pace = .wall }
            }
            .sensoryFeedback(.error, trigger: entry.misses)
            .onChange(of: entry.digits.count) {
                // After a wrong PIN the line below is what counts.
                if entry.trouble == nil { AccessibilityNotification.Announcement(FindWords.typed(entry.digits.count)).post() }
            }
            .onChange(of: line) {
                if let line { AccessibilityNotification.Announcement(line).post() }
            }
            .alert(FindWords.noOne, isPresented: $isHelpOpen) {
                Button("OK") {}
            } message: {
                Text(FindWords.remove)
            }
    }

    private var line: String? { FindWords.line(entry) }

    private var places: FindPlaces? {
        guard let measure, measure.window.size.width > 0 else { return nil }
        let space = WallSpace(size: measure.window.size, safe: measure.safe, column: columnEdge, isLargeText: letters.isAccessibilitySize,
                              letters: hundred / 100, folds: measure.window.folds)
        return FindPlaces.at(space, .pin, hasDone: true)
    }

    private var whole: some View {
        // What stands on the screen lies over it, not beside it in a stack: a part as high as the window would change the measure
        // from which its own place comes, and the row would end below the edge.
        Color.clear
            .onGeometryChange(for: WallMeasure.self) { WallMeasure($0) } action: { measure = $0 }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Colors.ground
                    if let places { parts(places) }
                }
                .ignoresSafeArea()
            }
        // Behind everything, up to each edge: with a list in front the ground above ended at the home bar.
        .background(Colors.ground)
        .ignoresSafeArea(.keyboard)
        .bars(columnEdge == nil ? [] : [BarItem(title: Words.done, symbol: Symbols.done, place: .leading) { close() }])
        .toolbar(columnEdge == nil ? .hidden : .automatic, for: .navigationBar, .bottomBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: What is there

    @ViewBuilder private func parts(_ places: FindPlaces) -> some View {
        if let list = places.list {
            ScrollView { all(list.width - 40) }.at(list, .topLeading)
        } else if let entry = places.entry {
            words(places.words.width).at(places.words, .topLeading)
            keys((entry.height - 3 * FindPlaces.keyGap) / 4).at(entry, .topLeading)
            foot.at(places.buttons, .topLeading)
        }
        if let done = places.done {
            RoundButton(Words.done, Symbols.done, size: 44) { close() }.at(done, .topLeading)
        }
    }

    /// With the largest letters one below the other, as high as each needs to be.
    private func all(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            title
            dots(width)
            if line != nil { said }
            keys(nil)
            foot
        }
        .padding(EdgeInsets(top: 12, leading: 20, bottom: 40, trailing: 20))
    }

    private func words(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title.lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            dots(width).frame(height: 30)
            Spacer(minLength: 0)
            said.frame(height: 40)
        }
    }

    private var title: some View {
        Text(FindWords.pin)
            .font(Styles.page)
            .foregroundStyle(Colors.ink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("pin.title")
    }

    private func dots(_ width: CGFloat) -> some View {
        PinDots(count: entry.digits.count, width: width) { entry.paste($0) }
    }

    private var said: some View { FindLine(text: line, isWaiting: entry.asked != nil) }

    private func keys(_ height: CGFloat?) -> some View {
        PinKeys(height: height, canDelete: !entry.digits.isEmpty) { digit in
            entry.press(digit)
        } delete: {
            entry.delete()
        }
    }

    private var foot: some View {
        VStack(spacing: 2) {
            FindButton(title: Words.unlock, isMain: entry.isEnough, height: FindPlaces.main) { entry.unlock() }
                .disabled(!entry.isEnough)
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityIdentifier("pin.unlock")
            Button { isHelpOpen = true } label: {
                HStack(spacing: 5) {
                    Text(FindWords.noOne)
                    Image(systemName: Symbols.next).imageScale(.small).accessibilityHidden(true)
                }
                .font(Styles.second.weight(.semibold))
                .foregroundStyle(Colors.ink)
                .frame(maxWidth: .infinity, minHeight: FindPlaces.quiet)
                .contentShape(.rect)
            }
            .buttonStyle(Pressed())
        }
    }

    // MARK: The PIN

    private func tryIt() async {
        guard let asked = entry.asked else { return }
        do {
            try await store.unlock(asked.digits)
            close()
        } catch {
            // Cancelled when somebody types on: then this is about digits that are gone.
            guard !Task.isCancelled else { return }
            entry.failed(error as? FrameError ?? .noAnswer)
        }
    }

    /// Not another cover that has come meanwhile.
    private func close() {
        if model.sheet == .pin { model.sheet = nil }
    }
}
