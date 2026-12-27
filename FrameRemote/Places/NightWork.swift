import Foundation
import Observation

/// Takes new dark hours to the frame. They are shown at once, and from here until the frame's state has them, too. What fails is taken
/// back, and said.
@MainActor @Observable
final class NightWork {
    /// The word on the switch, and in what is said when it fails.
    static let name = "Off at night"

    /// Rules that would turn the frame's screen on: somebody has to say yes first.
    var question: [String]?
    /// The time whose wheel is open. It is kept here and not in the row, so that whoever gives the panel its place can see it, too.
    var choice: NightChoice?
    /// Newer than the state, or still on their way.
    private var mine: [String]?
    /// When the frame had taken them on.
    private var savedAt: Date?
    @ObservationIgnored private var isAgreed = false
    @ObservationIgnored private var isSending = false
    @ObservationIgnored private var afterPIN: (rules: [String], at: Date)?
    @ObservationIgnored private let defaults: UserDefaults

    private static var all: [UUID: NightWork] = [:]

    init(_ defaults: UserDefaults = Places.defaults) { self.defaults = defaults }

    /// One for each frame, so that two panels never say different things.
    static func of(_ store: FrameStore) -> NightWork {
        let id = store.record.id
        if let known = all[id] { return known }
        let new = NightWork()
        all[id] = new
        return new
    }

    // MARK: What holds

    /// nil: the frame has not said.
    func rules(_ store: FrameStore) -> [String]? {
        guard let said = store.state?.config?.quietHours, store.state?.app?.starting != true else { return nil }
        guard let mine else { return said }
        if let savedAt, let stateAt = store.stateAt, stateAt > savedAt { return said }
        return mine
    }

    func reading(_ store: FrameStore) -> NightHours.Reading? { rules(store).map { NightHours.read($0) } }

    /// Those that hold, else the last ones that did: off and on again leaves them as they were.
    func hours(_ store: FrameStore) -> NightHours {
        if case .on(let hours)? = reading(store) { return hours }
        if case .on(let hours) = NightHours.read(defaults.stringArray(forKey: key(store.record.id)) ?? []) { return hours }
        return .usual
    }

    private func key(_ frame: UUID) -> String { "night." + frame.uuidString }

    func forget(_ frame: UUID) {
        defaults.removeObject(forKey: key(frame))
        NightWork.all[frame] = nil
    }

    // MARK: What a tap does

    /// False: nothing was sent, or not yet.
    func turn(_ isOn: Bool, _ store: FrameStore) -> Bool {
        var hours = self.hours(store)
        if let choice {
            self.choice = nil
            let chosen = choice.put(into: hours)
            if chosen.from != chosen.to { hours = chosen }
        }
        if !isOn { defaults.set(hours.rules, forKey: key(store.record.id)) }
        return change(to: isOn ? hours.rules : [], store)
    }

    func set(_ hours: NightHours, _ store: FrameStore) {
        if hours == self.hours(store) { return }
        if hours.from == hours.to {
            store.notice = Notice(text: "Both times are the same, so nothing was changed.", isError: true)
        } else {
            _ = change(to: hours.rules, store)
        }
    }

    /// Opens the wheel of one of the two times. Where it is open already, the same tap closes it.
    func choose(_ end: NightChoice.End, _ store: FrameStore) {
        let isOpen = choice?.end == end
        endChoice(store)
        if isOpen { return }
        let hours = self.hours(store)
        choice = NightChoice(end: end, minute: end == .from ? hours.from : hours.to)
    }

    /// What the wheel of this time says. nil: it is not open.
    func minute(of end: NightChoice.End) -> Int? { choice.flatMap { $0.end == end ? $0.minute : nil } }

    /// The wheel of the other time may still turn while it fades away, and says nothing any more.
    func turnWheel(_ end: NightChoice.End, to minute: Int) {
        if choice?.end == end { choice?.minute = minute }
    }

    /// Only now it is sent: while a wheel turned, the frame would go dark at every hour that passes by.
    func endChoice(_ store: FrameStore) {
        guard let choice else { return }
        self.choice = nil
        set(choice.put(into: hours(store)), store)
    }

    /// Yes to the question.
    func agree(_ rules: [String], _ store: FrameStore) { send(rules, store, isAgreed: true) }

    /// The PIN was right. Not for a tap from long ago, whose question was closed.
    func goOn(_ store: FrameStore) {
        guard let last = afterPIN else { return }
        afterPIN = nil
        if last.at.timeIntervalSinceNow > -180 { _ = change(to: last.rules, store) }
    }

    private func change(to rules: [String], _ store: FrameStore) -> Bool {
        afterPIN = nil
        if let error = FrameTrouble.of(store.link) {
            failed(rules, error, store)
            return false
        }
        if wakes(rules, store) {
            question = rules
            return false
        }
        send(rules, store)
        return true
    }

    /// One after the other, and of those that wait only the last.
    private func send(_ rules: [String], _ store: FrameStore, isAgreed: Bool = false) {
        store.notice = nil
        mine = rules
        savedAt = nil
        self.isAgreed = isAgreed
        guard !isSending else { return }
        isSending = true
        Task {
            while let rules = mine, savedAt == nil {
                do {
                    // This asks a frame that was silent for its state first, and so whether its screen is off.
                    _ = try await store.api()
                    if !self.isAgreed, wakes(rules, store) {
                        mine = nil
                        question = rules
                        break
                    }
                    _ = try await store.save(settings: ["quietHours": .array(rules.map { JSONValue.string($0) })])
                    if mine == rules {
                        savedAt = Date()
                        saved(rules, store)
                    }
                } catch {
                    let last = mine ?? rules
                    mine = nil
                    failed(last, error as? FrameError ?? .noAnswer, store)
                }
            }
            isSending = false
        }
    }

    private func saved(_ rules: [String], _ store: FrameStore) {
        // Without any rules the frame leaves its screen as it is, also in the morning.
        guard rules.isEmpty, store.isScreenOff else { return }
        store.notice = Notice(text: "The screen stays off until you turn it on.", button: Words.turnOn, seconds: 15) { [weak store] in
            store?.setScreen(true)
        }
    }

    private func failed(_ rules: [String], _ error: FrameError, _ store: FrameStore) {
        if error == .pinNeeded {
            afterPIN = (rules: rules, at: Date())
            store.onPINNeeded?()
            return
        }
        var again: (@MainActor () -> Void)?
        if FrameTrouble.canTryAgain(error) {
            again = { [weak self, weak store] in
                if let self, let store { self.send(rules, store) }
            }
        }
        store.notice = Notice(text: FrameTrouble.text(NightWork.name, error), isError: true, button: again == nil ? nil : Words.tryAgain,
                              act: again)
    }

    // MARK: The screen

    private func wakes(_ rules: [String], _ store: FrameStore) -> Bool {
        let config = store.state?.config
        return store.isScreenOff && NightWork.wakes(config?.quietHours ?? [], rules, config, at: Date())
    }

    /// Whether the frame turns its screen on when it gets these rules. It does so when they end a dark time, and by the first rules of
    /// all if it is not dark by them now, whoever has turned the screen off.
    static func wakes(_ old: [String], _ new: [String], _ config: FrameState.Config?, at date: Date) -> Bool {
        func isDark(_ rules: [String]) -> Bool {
            var asked = config ?? FrameState.Config()
            asked.quietHours = rules
            return DarkHours.end(asked, from: date) != nil
        }
        return !new.isEmpty && !isDark(new) && (old.isEmpty || isDark(old))
    }
}
