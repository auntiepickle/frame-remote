import SwiftUI
import UIKit

/// One dot for each digit, and never less than four. VoiceOver says how many there are.
struct PinDots: View {
    let count: Int
    let width: CGFloat
    let paste: (String) -> Void
    private static let size: CGFloat = 16

    var body: some View {
        let all = max(PinEntry.least, count)
        // Twelve of them stand closer.
        let gap = min(14, (width - CGFloat(all) * PinDots.size) / CGFloat(all - 1))
        HStack(spacing: max(2, gap)) {
            ForEach(0..<all, id: \.self) { at in
                Circle()
                    .strokeBorder(Color.white.opacity(at < count ? 1 : 0.6), lineWidth: at < count ? PinDots.size / 2 : 2)
                    .frame(width: PinDots.size, height: PinDots.size)
            }
        }
        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .contextMenu {
            Button("Paste", systemImage: "doc.on.clipboard") { pasteNow() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PIN")
        .accessibilityValue(FindWords.typed(count))
        .accessibilityAction(named: "Paste") { pasteNow() }
        .accessibilityIdentifier("pin.field")
    }

    /// iOS asks whether it may.
    private func pasteNow() { paste(UIPasteboard.general.string ?? "") }
}

/// The digits as on a phone. The keys of a keyboard do the same.
struct PinKeys: View {
    /// nil: as high as the letters need.
    let height: CGFloat?
    let canDelete: Bool
    let press: (Character) -> Void
    let delete: () -> Void

    var body: some View {
        VStack(spacing: FindPlaces.keyGap) {
            row("1", "2", "3")
            row("4", "5", "6")
            row("7", "8", "9")
            HStack(spacing: FindPlaces.keyGap) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 1).accessibilityHidden(true)
                key("0")
                back
            }
        }
    }

    private func row(_ first: Character, _ second: Character, _ third: Character) -> some View {
        HStack(spacing: FindPlaces.keyGap) {
            key(first)
            key(second)
            key(third)
        }
    }

    private func key(_ digit: Character) -> some View {
        Button { press(digit) } label: {
            Text(String(digit))
                .font(.title2.weight(.medium).monospacedDigit())
                .foregroundStyle(Colors.ink)
                .frame(maxWidth: .infinity, minHeight: FindPlaces.quiet)
                .frame(height: height)
                .background(Colors.fill, in: .rect(cornerRadius: 20))
                .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(Pressed())
        .keyboardShortcut(KeyEquivalent(digit), modifiers: [])
        .accessibilityIdentifier("pin.\(digit)")
    }

    private var back: some View {
        Button { delete() } label: {
            Label("Delete", systemImage: Symbols.delete)
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .foregroundStyle(Colors.ink)
                .frame(maxWidth: .infinity, minHeight: FindPlaces.quiet)
                .frame(height: height)
                .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(Pressed())
        .disabled(!canDelete)
        .keyboardShortcut(.delete, modifiers: [])
        .accessibilityIdentifier("pin.delete")
    }
}
