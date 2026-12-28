import Foundation

/// The piece that the screen shows. Its name, its picture and what the buttons act on change together, and not before the picture is there.
struct WallPiece: Equatable {
    var key: PieceKey
    var title: String
    /// The artist and the year; without an artist where it is from.
    var second = ""
}

/// What the screen itself says after a tap that went well.
struct WallAnswer: Equatable {
    enum Kind: Equatable {
        case more, less, takenDown(WallPiece)
        /// Next or Previous, while the frame's screen is off: that changes nothing that anybody could see.
        case screenOff
        /// Once, on the first wall of all.
        case tip
    }
    var kind: Kind
    /// Said for the first seconds, or until the next piece hangs. After that only where words are shown anyway.
    var isNew = true
}

/// All that the words come from, at one moment.
struct WallNow {
    var link = LinkState.fresh
    var state: FrameState? = nil
    /// When the state was asked for.
    var stateAt: Date? = nil
    var going: Going? = nil
    /// The store's: something failed.
    var failure: String? = nil
    var failureButton: String? = nil
    var answer: WallAnswer? = nil
    /// Somebody has tapped "Try again".
    var isTrying = false
    /// The first answer is late.
    var isSlow = false
    /// It hangs since a moment ago.
    var hasArrived = false
    /// The dark hours are the reason that the screen is off, and end then.
    var darkUntil: Date? = nil
    var date = Date()
}

/// The line of time: one thing, and at most one button.
struct WallLine: Equatable {
    enum Mark { case none, wait, arrived, lost }
    enum Act: Equatable {
        case tryAgain, failure, putBack(PieceKey), takeNoteDown, dismissMusic, unlock, settings, find, collection, turnOn
    }

    var text: String
    /// The same on the capsule at rest. nil: at rest there is nothing that has to be said.
    var short: String? = nil
    var mark = Mark.none
    var button: String? = nil
    /// What VoiceOver says for the button, where its title does not say what it acts on.
    var spoken: String? = nil
    var act: Act? = nil
}

/// The state in words. Everything here is a plain function of what it is given.
enum WallWords {
    // MARK: The piece

    static func piece(_ current: FrameState.Current, _ known: Piece?) -> WallPiece {
        let title = [current.title, known?.title, current.originalFileName.map(withoutEnding)].first(where: isSaid) ?? nil
        return WallPiece(key: current.key, title: title ?? "Untitled",
                         second: artist(current.credit ?? known?.credit) ?? current.gallery ?? current.album ?? "")
    }

    /// One that does not hang yet: `title` is what the frame has said of it.
    static func piece(_ key: PieceKey, title: String?, _ known: Piece?) -> WallPiece {
        let name = [title, known?.title, known?.name.map(withoutEnding)].first(where: isSaid) ?? nil
        return WallPiece(key: key, title: name ?? "Untitled", second: artist(known?.credit) ?? "")
    }

    private static func isSaid(_ text: String?) -> Bool { text?.isEmpty == false }

    private static func withoutEnding(_ file: String) -> String { (file as NSString).deletingPathExtension }

    private static func artist(_ credit: Credit?) -> String? {
        guard let artist = credit?.artist, !artist.isEmpty else { return nil }
        guard let date = credit?.date, !date.isEmpty else { return artist }
        return "\(artist), \(date)"
    }

    /// Whether nothing of the picture may be cut at rest: games, a note or music over a piece, and somebody's own photos and videos. What
    /// the app does not know yet counts as one of these.
    static func isWhole(_ state: FrameState?, _ known: Piece?) -> Bool {
        guard let state, let current = state.media?.current, let known else { return true }
        if current.isGame || isCovered(state) { return true }
        return isWhole(type: known.type, current.credit ?? known.credit)
    }

    /// The same for a piece that does not hang: as it will be when it does.
    static func isWhole(_ known: Piece?) -> Bool {
        guard let known, !known.isGame else { return true }
        return isWhole(type: known.type, known.credit)
    }

    private static func isWhole(type: String?, _ credit: Credit?) -> Bool {
        guard type == "image" || type == "video" else { return false }
        return credit == nil || credit == Credit()
    }

    /// Something else lies over the piece.
    static func isCovered(_ state: FrameState?) -> Bool {
        state?.pixel?.active == true || state?.nowPlaying?.takeover?.showing == true
    }

    // MARK: The line of time

    /// The first that applies. nil: there is nothing to say.
    static func line(_ now: WallNow) -> WallLine? {
        if let line = lost(now) { return line }
        if let failure = now.failure {
            return WallLine(text: failure, short: brief(failure), button: now.failureButton, act: now.failureButton == nil ? nil : .failure)
        }
        // What was taken down stands before what comes next, or its button would come too late.
        if let line = now.answer.flatMap({ takenDown($0, isGoing: now.going != nil) }) { return line }
        if let going = now.going { return line(for: going) }
        if let answer = now.answer, let line = line(for: answer, now) { return line }
        if now.state == nil || now.link == .asking {
            // What the phone remembers of the last time says nothing about now.
            return WallLine(text: looking, short: now.isSlow ? looking : nil, mark: .wait)
        }
        if let line = instead(now) { return line }
        if now.hasArrived { return WallLine(text: Words.hanging, short: Words.hanging, mark: .arrived) }
        let text = time(now)
        return text.isEmpty ? nil : WallLine(text: text)
    }

    private static let looking = "Looking for the frame…"

    /// On the capsule one sentence has no period. Where there are two, both keep theirs.
    private static func brief(_ text: String) -> String {
        text.hasSuffix(".") && !text.contains(". ") ? String(text.dropLast()) : text
    }

    /// The frame does not answer, or not as it should.
    private static func lost(_ now: WallNow) -> WallLine? {
        switch now.link {
        case .asking, .fresh:
            return nil
        case .silent(let since):
            if now.isTrying { return WallLine(text: looking, short: looking, mark: .wait) }
            var line = WallLine(text: "\(Words.silent). Last seen \(time(since, now)).", short: Words.silent, mark: .lost,
                                button: Words.tryAgain, act: .tryAgain)
            if let failure = now.failure {
                // "“Next” wasn't sent. Can't reach the frame. Last seen 9:20 PM.": there is room for the first two.
                line.text = failure.components(separatedBy: " Last seen ")[0]
                line.short = brief(failure.components(separatedBy: " \(Words.silent)")[0])
                if now.failureButton != nil { line.act = .failure }
            }
            return line
        case .starting(let phase):
            let what = phase.map { $0.isEmpty ? "" : ": \($0)" } ?? ""
            return WallLine(text: "The frame is starting\(what)", short: "The frame is starting", mark: .wait)
        case .pinNeeded:
            return WallLine(text: "This frame has a PIN.", short: "This frame has a PIN", button: Words.unlock, act: .unlock)
        case .networkRefused:
            return WallLine(text: "Allow Local Network in Settings, so \(Words.app) can reach your frame.", short: "Local Network is off",
                            mark: .lost, button: "Open Settings", act: .settings)
        case .unknownName:
            return WallLine(text: "Your frame does not accept this address yet.", short: "Address not accepted", mark: .lost,
                            button: "Find it", spoken: "Find the frame", act: .find)
        }
    }

    private static func line(for going: Going) -> WallLine {
        func waits(_ text: String) -> WallLine { WallLine(text: text, short: text, mark: .wait) }
        switch going.step {
        case .asking, .noAnswer:
            return waits("Asking the frame…")
        case .onItsWay:
            return waits("On the wall in a moment")
        case .gettingReady(let progress, let remaining, let soFar):
            if let remaining, remaining > 0 { return waits("On the wall in about \(length(remaining))") }
            if let progress, progress > 0 { return waits("Getting it ready, \(Int((min(progress, 1) * 100).rounded()))%") }
            return waits(soFar > 3 ? "Getting it ready, \(length(soFar)) so far" : "Getting it ready")
        case .failed(let reason):
            let what = "Can’t show \(going.title ?? "it")"
            guard let last = reason.last else { return WallLine(text: what + ".", short: what) }
            return WallLine(text: "\(what). \(reason)\(".!?…".contains(last) ? "" : ".")", short: what)
        }
    }

    /// Whether the page of the games says the same by itself: beside a game stands what has become of it. `going` is what the store
    /// follows; nil: at most the picture is late, or it hangs since a moment ago.
    static func isSaidByGames(_ now: WallNow, _ going: Going?, isDrawnGame: (PieceKey) -> Bool) -> Bool {
        guard lost(now) == nil, now.failure == nil else { return false }
        if case .takenDown? = now.answer?.kind { return false }
        guard let going else { return (now.going != nil || now.hasArrived) && now.state?.media?.current?.isGame == true }
        // Only a cartridge has a title and no key. Its row gives the reason, too, when it could not be shown.
        guard let key = going.key else { return going.title != nil }
        // Beside a drawn game the button is there again then, and says nothing.
        if case .failed = going.step { return false }
        return isDrawnGame(key)
    }

    private static func takenDown(_ answer: WallAnswer, isGoing: Bool) -> WallLine? {
        guard case .takenDown(let piece) = answer.kind else { return nil }
        // Once another piece hangs, the line has to say which one it means.
        return WallLine(text: isGoing ? "Taken down. It’s in \(Words.storage)." : "“\(piece.title)” is in \(Words.storage).",
                        short: answer.isNew ? "Taken down" : nil, mark: isGoing ? .wait : .none, button: Words.putBack,
                        spoken: "\(Words.putBack) \(piece.title)", act: .putBack(piece.key))
    }

    /// nil: that is over.
    private static func line(for answer: WallAnswer, _ now: WallNow) -> WallLine? {
        let isInOrder = now.state?.media?.playlist?.shuffleMode == "off"
        let text: String
        switch answer.kind {
        case .screenOff:
            guard now.state?.media?.screenOn == false else { return nil }
            return WallLine(text: off(now) + ".", short: "The screen is off", button: Words.turnOn, act: .turnOn)
        case .tip:
            text = "Tap the picture to see all of it"
        case _ where isInOrder: text = "The wall plays in order; this changes nothing now."
        case .less: text = "You’ll see this half as often."
        case .more, .takenDown: text = "You’ll see this more often."
        }
        return WallLine(text: text, short: answer.isNew ? brief(text) : nil)
    }

    /// No piece is to be seen, or something lies over it.
    private static func instead(_ now: WallNow) -> WallLine? {
        guard let state = now.state else { return nil }
        if state.media?.screenOn == false {
            return WallLine(text: off(now) + ".")
        }
        if state.pixel?.active == true {
            let text = (state.pixel?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return WallLine(text: text.isEmpty ? "A note hangs." : "A note hangs: “\(text)”", short: "A note hangs", button: Words.takeDown,
                            spoken: "\(Words.takeDown) the note", act: .takeNoteDown)
        }
        if state.nowPlaying?.takeover?.showing == true {
            return WallLine(text: "Music is on the wall.", short: "Music is on the wall", button: "Back to the art", act: .dismissMusic)
        }
        if state.media?.current == nil, state.media?.rotationAssets == 0 {
            return WallLine(text: "Nothing is on the wall.", short: "Nothing is on the wall", button: Words.collection, act: .collection)
        }
        return nil
    }

    /// Why the wall is black. A dark time that is over was not the reason.
    static func off(_ now: WallNow) -> String {
        guard let end = now.darkUntil, end > now.date else { return "The frame’s screen is off" }
        return "Off until \(time(end, now))"
    }

    // MARK: Until when

    private static func time(_ now: WallNow) -> String {
        let played = game(now.state)
        if !played.isEmpty { return played }
        let until = end(now).map { "Until \(time($0, now))" }
        if now.state?.media?.current?.byHand == true {
            let galleries = now.state?.media?.playlist?.selected ?? []
            let back = "back to \(galleries.count == 1 ? galleries[0] : "the galleries")"
            return until.map { "\($0), then \(back)." } ?? ""
        }
        let next = now.state?.media?.upNext?.title.map { "Next: \($0)" }
        return [until, next].compactMap { $0 }.joined(separator: " · ")
    }

    /// Below a picture that is whole at rest, behind its title.
    static func small(_ now: WallNow) -> String {
        guard now.link == .fresh, now.state?.media?.screenOn != false else { return "" }
        let played = game(now.state)
        return played.isEmpty ? end(now).map { "Until \(time($0, now))" } ?? "" : played
    }

    private static func game(_ state: FrameState?) -> String {
        guard let game = state?.media?.game else { return "" }
        var parts: [String] = []
        // One game alone needs no number.
        if let done = game.done, done >= 0, game.games != 1 {
            parts.append(game.games.map { "Game \(min(done + 1, $0)) of \($0)" } ?? "Game \(done + 1)")
        }
        if let left = game.leftSeconds, left > 0 {
            parts.append("\(parts.isEmpty ? "About" : "about") \(max(1, Int((Double(left) / 60).rounded()))) min left")
        }
        return parts.joined(separator: ", ")
    }

    /// When the wall goes on. nil: not by the clock, or that moment has passed.
    private static func end(_ now: WallNow) -> Date? {
        guard let seconds = now.state?.media?.nextRotationInSeconds, seconds >= 0, let asked = now.stateAt else { return nil }
        let end = asked.addingTimeInterval(seconds)
        return end > now.date ? end : nil
    }

    /// The day only when it is another one.
    private static func time(_ date: Date, _ now: WallNow) -> String {
        let isNear = Calendar.current.isDate(date, inSameDayAs: now.date) || date > now.date
        return isNear ? date.formatted(date: .omitted, time: .shortened) : date.formatted(.dateTime.day().month().hour().minute())
    }

    private static func length(_ seconds: Int) -> String {
        seconds < 90 ? "\(seconds) sec" : "\(Int((Double(seconds) / 60).rounded())) min"
    }
}
