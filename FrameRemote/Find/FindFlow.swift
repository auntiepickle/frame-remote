import Foundation

/// A frame that has answered, as far as somebody can tell it by that.
struct FoundFrame: Equatable {
    enum Shows: Equatable { case piece(String), note, music, nothing, dark, starting }

    var address: FrameAddress
    /// `app.id`; nil from an older frame.
    var id: String?
    /// "": nobody has given it one.
    var name = ""
    var hasPIN = false
    var shows = Shows.nothing
    /// The piece that hangs there for all to see.
    var key: PieceKey?
    var t: Int?
    /// It gives the picture of its wall in the size that this page needs, and without a PIN.
    var isSharp = false

    init(_ state: FrameState, at address: FrameAddress) {
        self.address = address
        id = state.app?.id
        name = state.app?.name ?? ""
        hasPIN = state.app?.pinSet == true
        if state.app?.starting == true {
            shows = .starting
        } else if state.media?.screenOn == false {
            shows = .dark
        } else if state.pixel?.active == true {
            shows = .note
        } else if state.nowPlaying?.takeover?.showing == true {
            shows = .music
        } else if let current = state.media?.current {
            shows = .piece(WallWords.piece(current, nil).title)
            key = current.key
            t = PictureRef.stamp(current.mtime)
            // Not while the frame shows its address over the picture.
            isSharp = !hasPIN && state.pieceInSight == current.key && state.app?.can?.contains("sharp") == true
        }
    }

    /// The record to use from now on. A frame that is known already keeps its own, and with it the PIN and all that the phone has kept.
    func record(_ known: [FrameRecord]) -> FrameRecord {
        let new = name.isEmpty ? FrameRecord.unnamed : name
        let same = known.first { $0.frameID != nil && $0.frameID == id } ?? known.first { old in
            // An older frame has no id. The same name at the same address will do.
            (old.frameID == nil || id == nil) && old.name == new && (old.home == address || old.away == address)
        }
        guard var record = same else { return FrameRecord(name: new, home: address) }
        if record.home != address, record.away != address {
            // Of the two addresses the one stays that answered last.
            if record.lastAddress == record.home { record.away = address } else { record.home = address }
        }
        return record
    }
}

/// Where somebody is on the way to a frame. What happens goes in, and the next step comes out; nothing here asks or waits.
struct FindFlow: Equatable {
    enum Step: Equatable {
        case begin, looking, found(FoundFrame), nowhere(FrameError), refused, typing
    }

    /// Why what was typed led nowhere.
    enum Trouble: Equatable { case noAddress, failed(FrameError) }

    /// What is being asked. The count makes the same question once more another one: a task goes by it. An address only when it was typed.
    struct Search: Equatable {
        var address: FrameAddress?
        var count: Int
    }

    private(set) var step = Step.begin
    private(set) var search: Search?
    private(set) var trouble: Trouble?
    /// It takes longer than it mostly does.
    var isSlow = false
    /// Stays, whatever else happens.
    var typed = "" {
        didSet {
            guard typed != oldValue else { return }
            trouble = nil
            if step == .typing { search = nil }
        }
    }
    private var count = 0

    var isAsking: Bool { search != nil }

    mutating func look() {
        step = .looking
        trouble = nil
        ask(nil)
    }

    mutating func type() {
        step = .typing
        trouble = nil
        search = nil
    }

    mutating func connect() {
        guard step == .typing else { return }
        guard let address = FrameAddress(typed: typed) else {
            search = nil
            trouble = .noAddress
            return
        }
        trouble = nil
        ask(address)
    }

    mutating func answered(_ state: FrameState, at address: FrameAddress) {
        guard search != nil else { return }
        step = .found(FoundFrame(state, at: address))
        search = nil
    }

    mutating func failed(_ error: FrameError) {
        guard let last = search else { return }
        search = nil
        if error == .networkRefused {
            step = .refused
            // Asked on, quietly: it goes on by itself once iOS allows it.
            ask(last.address)
        } else if last.address != nil {
            step = .typing
            trouble = .failed(error)
        } else {
            step = .nowhere(error)
        }
    }

    /// iOS allows it now.
    mutating func goOn() {
        guard step == .refused, let last = search else { return }
        step = last.address == nil ? .looking : .typing
        ask(last.address)
    }

    private mutating func ask(_ address: FrameAddress?) {
        count += 1
        isSlow = false
        search = Search(address: address, count: count)
    }
}
