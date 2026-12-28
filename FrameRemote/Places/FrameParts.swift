import SwiftUI

// What the panels of the frame are made of.

/// A name and a switch. All of the row can be pressed.
struct FrameSwitch: View {
    let title: String
    /// For the walks of the tests.
    let id: String
    let isOn: Bool
    /// False: it was not sent, and the switch goes back.
    let set: (Bool) -> Bool
    /// iOS moves its switch by itself, so it needs a value of its own to be moved back.
    @State private var shown: Bool

    init(_ title: String, id: String, isOn: Bool, set: @escaping (Bool) -> Bool) {
        self.title = title
        self.id = id
        self.isOn = isOn
        self.set = set
        _shown = State(initialValue: isOn)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Beside the switch and not its own label: were that to switch by itself as well, a tap would lead there and back.
            Button { shown.toggle() } label: {
                Text(title)
                    .font(Styles.button)
                    .foregroundStyle(Colors.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .accessibilityHidden(true)
            Toggle(title, isOn: $shown)
                .labelsHidden()
                .tint(Colors.accent)
                .accessibilityIdentifier(id)
        }
        .onChange(of: isOn) { shown = isOn }
        .onChange(of: shown) {
            if shown != isOn, !set(shown) { shown = isOn }
        }
    }
}

/// A row that opens something.
struct FrameLink: View {
    let title: String
    var value: String? = nil
    var symbol = Symbols.next
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 12) {
                Text(title).font(Styles.button).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let value { Text(value).font(Styles.second).foregroundStyle(Colors.faint) }
                Image(systemName: symbol).font(Styles.small).accessibilityHidden(true)
            }
            .foregroundStyle(Colors.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
    }
}

extension Symbols {
    /// A tap leaves the app here.
    static let website = "arrow.up.right"
}

/// A name and what is known about it. It can be pressed only where it can be changed on the frame's website, and then leads there.
struct FrameFact: View {
    let title: String
    let value: String
    var second: String? = nil
    var website: URL? = nil
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let website {
            Button { openURL(website) } label: {
                HStack(spacing: 12) {
                    words
                    Image(systemName: Symbols.website).font(Styles.small).foregroundStyle(Colors.ink).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(Pressed())
            .accessibilityHint("Opens the frame’s website")
        } else {
            words.accessibilityElement(children: .combine)
        }
    }

    private var words: some View {
        let isLarge = letters.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Styles.button).foregroundStyle(Colors.ink)
                if let second { Text(second).font(Styles.second).foregroundStyle(Colors.faint).multilineTextAlignment(.leading) }
            }
            Text(value)
                .font(Styles.running)
                .foregroundStyle(Colors.faint)
                .multilineTextAlignment(isLarge ? .leading : .trailing)
                .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .trailing)
        }
        // Two lines fill the row, and would touch those of the next one.
        .padding(.vertical, second == nil ? 0 : 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }
}

/// One of a few to choose from.
struct FrameChip: View {
    let title: String
    var isOn = false
    /// With the largest letters some words need a second one.
    var lines = 1
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(title)
                .font(Styles.second.weight(.semibold).monospacedDigit())
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isOn ? Colors.onInk : Colors.ink)
                .padding(.horizontal, 15)
                .frame(minWidth: 44, minHeight: 44)
                .background(isOn ? Colors.on : Colors.fill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(Pressed())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
