import Foundation

/// A frame that has answered, as far as somebody can tell it by that.
struct FoundFrame: Equatable {
    enum Shows: Equatable { case piece(String), note, music, nothing, dark, starting }

    var address: FrameAddress
    /// Found by its number, and not by the name or by what was typed.
    var isByNumber = false
    /// The name that every frame has at first. nil: it is not known to be this one's, for something else has answered to it.
    var usual: FrameAddress?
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

    init(_ state: FrameState, at address: FrameAddress, usual: FrameAddress? = nil, isByNumber: Bool = false) {
        self.address = address
        self.usual = usual
        self.isByNumber = isByNumber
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

    /// Which of the known ones it is; nil: none of them. Where it was found says nothing: a router gives numbers to others, too.
    func same(_ known: [FrameRecord]) -> FrameRecord? {
        known.first { $0.frameID != nil && $0.frameID == id } ?? known.first { old in
            // An older frame has no id. The same name at the same address will do.
            (old.frameID == nil || id == nil) && old.name == called && old.addresses.contains(address)
        }
    }

    enum Kind { case known, new, unclear }

    /// For somebody who wants one more. A known one is never taken for a new one: `unclear` is one that may be a known one whose id the
    /// phone has not learned yet.
    func kind(_ known: [FrameRecord]) -> Kind {
        if let id, known.contains(where: { $0.frameID == id }) { return .known }
        // The phone keeps a frame's name up to date. So only those of the same name can be the same.
        let alike = known.filter { $0.name == called && ($0.frameID == nil || id == nil) }
        if alike.isEmpty { return .new }
        return id == nil ? .known : .unclear
    }

    /// It answers where a known one is that has its name: then this is the id of that one.
    func teach(_ known: inout [FrameRecord]) {
        guard let id, !known.contains(where: { $0.frameID == id }),
              let at = known.firstIndex(where: { $0.frameID == nil && $0.name == called && $0.addresses.contains(address) }) else { return }
        known[at].frameID = id
    }

    private var called: String { name.isEmpty ? FrameRecord.unnamed : name }

    /// The record to use from now on. A frame that is known already keeps its own, and with it the PIN and all that the phone has kept.
    func record(_ known: [FrameRecord]) -> FrameRecord {
        let new = called
        guard var record = same(known) else {
            // With its id, by which no other one is ever taken for it. The name only where nobody else has it.
            guard isByNumber, let usual, !known.contains(where: { $0.addresses.contains(usual) }) else {
                return FrameRecord(name: new, home: address, frameID: id)
            }
            // The name may answer the next time, and the number may be another one some day.
            return FrameRecord(name: new, home: usual, number: address, frameID: id, lastAddress: address)
        }
        if isByNumber {
            // What was known stays: the name, and the way from elsewhere.
            if record.home != address, record.away != address { record.number = address }
            record.lastAddress = address
        } else if !record.addresses.contains(address) {
            // Of the two addresses the one stays that answered last.
            let isHome = record.lastAddress == record.home || (record.number != nil && record.lastAddress == record.number)
            if isHome { record.away = address } else { record.home = address }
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

    /// Somebody wants one more: those that are known are not what is looked for.
    var isAnother = false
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

    mutating func answered(_ state: FrameState, at address: FrameAddress, usual: FrameAddress? = nil, isByNumber: Bool = false) {
        guard search != nil else { return }
        step = .found(FoundFrame(state, at: address, usual: usual, isByNumber: isByNumber))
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
