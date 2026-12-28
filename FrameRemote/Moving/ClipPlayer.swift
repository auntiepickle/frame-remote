import CoreGraphics
import QuartzCore
import UIKit

/// Where a clip is seen.
@MainActor
protocol ClipStage: AnyObject {
    /// Where it lies in its window, and that window. nil: it is in none.
    var place: (rect: CGRect, window: CGRect)? { get }
    func show(_ picture: CGImage)
    /// The still below is seen again.
    func clear()
}

/// One place for a clip, and how far it is.
@MainActor
final class ClipSeat {
    fileprivate(set) weak var stage: (any ClipStage)?
    fileprivate(set) var ref: ClipRef?
    /// Its page is in front.
    fileprivate var isInFront = false
    fileprivate var isOpened = false
    /// The still below is not its own: its first picture is shown also where nothing may move.
    fileprivate var isAlone = false

    fileprivate(set) var isPlaying = false
    fileprivate(set) var hasPicture = false
    fileprivate var reel: ClipReel?
    /// Those that are drawn, by their places in the clip: from the first one on, or a few ahead.
    fileprivate var pictures: [Int: ClipPicture] = [:]
    /// All of them are kept.
    fileprivate var isKept = true
    /// What it holds when it plays, in bytes. nil: it has not been opened yet.
    fileprivate var size: Int?
    /// The next one to be shown.
    fileprivate var next = 0
    fileprivate var openedAt = 0.0
    fileprivate var hasBegun = false
    fileprivate var dueAt = 0.0
    fileprivate var isDrawing = false
    fileprivate var work: Task<Void, Never>?
    /// Counted up with each beginning and end: what was asked for before is late.
    fileprivate var turn = 0
    fileprivate var retryAt = 0.0
    fileprivate var rect: CGRect?

    fileprivate init(_ stage: any ClipStage) { self.stage = stage }
}

/// Plays all clips of the app, by one clock. Which of them play it decides when the list has come to rest; a clip that has to stop keeps
/// its last picture, and goes on from there.
@MainActor
final class ClipPlayer {
    typealias Film = @MainActor (ClipRef, _ mayFetch: Bool) async -> Data?

    private(set) var rules = ClipRules()
    /// For the pictures of all clips together, in bytes.
    private(set) var memory: Int
    /// What a picture takes to be drawn, in seconds, on the average of the last ones of those clips that are drawn anew in each round.
    private(set) var cost: Double?
    /// How many files are being read and pictures drawn. A test lets its clock stand still meanwhile.
    private(set) var underWay = 0

    private let film: Film
    private let drop: @MainActor (ClipRef) -> Void
    private let desk = ClipDesk()
    private var clock: ClipClock?
    private let ceiling: Int
    /// What `memory` is when iOS is content.
    private let wholeMemory: Int
    /// The last warning, or the last time that it got some of its memory back.
    private var warnedAt = -Double.infinity
    private var seats: [Int: ClipSeat] = [:]
    private var lastID = 0
    private var motion = ClipMotion()
    private var window = CGRect.zero
    private var lastTick: Double?
    private var chosenAt = -Double.infinity
    /// After a warning nothing begins until then.
    private var restUntil = -Double.infinity

    private enum Seconds {
        /// How often it looks who plays.
        static let choice = 0.3
        /// Between the beginnings of two clips, so that a page does not start like a row of lamps.
        static let between = 0.11
        /// After a clip that did not come, and after one that must not be fetched.
        static let failed = 20.0, sparing = 60.0
        static let warned = 10.0
        /// So long nothing must have been wrong before it takes some more memory again.
        static let quiet = 120.0
        /// More than this and the clip goes on from now, rather than hurry after its time.
        static let late = 0.25
    }

    /// `hasClock` false: a test counts the time.
    init(processors: Int = ProcessInfo.processInfo.activeProcessorCount,
         phone: UInt64 = ProcessInfo.processInfo.physicalMemory, hasClock: Bool = true, film: @escaping Film,
         drop: @escaping @MainActor (ClipRef) -> Void = { _ in }) {
        self.film = film
        self.drop = drop
        ceiling = ClipLimits.ceiling(processors: processors)
        wholeMemory = ClipLimits.memory(ofPhone: phone)
        memory = wholeMemory
        guard hasClock else { return }
        clock = ClipClock { [weak self] in self?.tick($0) }
        watch(.NSProcessInfoPowerStateDidChange) { $0.readPhone() }
        watch(ProcessInfo.thermalStateDidChangeNotification) { $0.readPhone() }
        watch(UIApplication.didReceiveMemoryWarningNotification) { $0.freeMemory() }
        readPhone()
    }

    convenience init(_ shelf: ClipShelf) {
        self.init(film: { [weak shelf] ref, mayFetch in await shelf?.film(ref, mayFetch: mayFetch) },
                  drop: { [weak shelf] in shelf?.drop($0) })
    }

    private func watch(_ name: Notification.Name, _ act: @escaping @MainActor (ClipPlayer) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
    }

    private func readPhone() {
        let phone = ProcessInfo.processInfo
        follow {
            $0.isLowPower = phone.isLowPowerModeEnabled
            $0.isHot = phone.thermalState == .serious || phone.thermalState == .critical
        }
    }

    // MARK: From outside

    func follow(_ change: (inout ClipRules) -> Void) {
        var new = rules
        change(&new)
        guard new != rules else { return }
        rules = new
        for seat in seats.values {
            seat.retryAt = 0
            if !new.mayPlay { stop(seat) }
        }
        run()
    }

    func seat(_ stage: any ClipStage) -> ClipSeat {
        let seat = ClipSeat(stage)
        lastID += 1
        seats[lastID] = seat
        return seat
    }

    func set(_ seat: ClipSeat, _ ref: ClipRef?, isInFront: Bool, isOpened: Bool = false, isAlone: Bool = false) {
        if seat.ref != ref {
            stop(seat)
            // A new version of the same one takes the place of the old one when it is here.
            if seat.ref?.key != ref?.key { empty(seat) }
            seat.ref = ref
            seat.next = 0
            seat.size = nil
            seat.retryAt = 0
        }
        if isOpened, !seat.isOpened { seat.retryAt = 0 }
        seat.isOpened = isOpened
        seat.isAlone = isAlone
        seat.isInFront = isInFront
        if !isInFront { stop(seat) }
        run()
    }

    func leave(_ seat: ClipSeat) {
        stop(seat)
        seats = seats.filter { $0.value !== seat }
        run()
    }

    /// iOS wants memory back.
    func freeMemory() {
        for seat in seats.values {
            stop(seat)
            if seat.rect.map({ !$0.intersects(window) }) ?? true { empty(seat) }
        }
        memory = wholeMemory / 2
        warnedAt = lastTick ?? CACurrentMediaTime()
        restUntil = warnedAt + Seconds.warned
        run()
    }

    /// The pictures that are held now, in bytes.
    var bytes: Int { seats.values.reduce(0) { $0 + $1.pictures.count * ($1.reel?.bytes ?? 0) } }
    var playingCount: Int { seats.values.filter { $0.isPlaying }.count }

    // MARK: The clock

    /// Only while there is something for it to do.
    private func run() {
        let isWanted = rules.isInFront && seats.values.contains { seat in
            seat.ref != nil && seat.isInFront && (rules.mayPlay || seat.isAlone && !seat.hasPicture)
        }
        if !isWanted {
            lastTick = nil
            motion = ClipMotion()
        }
        clock?.pace = !isWanted ? .none : playingCount > 0 ? .quick : .slow
    }

    /// `now`: when the picture will be seen, in seconds.
    func tick(_ now: Double) {
        let past = lastTick.map { now - $0 } ?? 0
        lastTick = now
        look(past)
        if motion.isAtRest, now >= max(chosenAt + Seconds.choice, restUntil) {
            chosenAt = now
            choose(now)
        }
        // They stand still while a list runs fast. All of the time then belongs to the list.
        if !motion.isFast { for seat in seats.values where seat.isPlaying { step(seat, now) } }
        run()
    }

    /// Where they all are, and how far they have come.
    private func look(_ past: Double) {
        var moved: CGFloat = 0
        for seat in seats.values {
            guard seat.ref != nil, seat.isInFront, let (rect, window) = seat.stage?.place else {
                seat.rect = nil
                stop(seat)
                // iOS has taken the view of a tile out of a long list, and it would keep its last picture.
                if seat.isInFront { empty(seat) }
                continue
            }
            if let old = seat.rect { moved = max(moved, abs(rect.midX - old.midX), abs(rect.midY - old.midY)) }
            seat.rect = rect
            self.window = window
            guard !rect.intersects(window) else { continue }
            if seat.isPlaying { stop(seat) }
            // Or it has left it there.
            if seat.hasPicture, !rect.intersects(window.insetBy(dx: -window.width / 2, dy: -window.height / 2)) { empty(seat) }
        }
        motion.saw(moved, in: past)
    }

    private func choose(_ now: Double) {
        let places = seats.compactMap { id, seat -> ClipChoice.Place? in
            guard seat.ref != nil, now >= seat.retryAt, let rect = seat.rect else { return nil }
            return ClipChoice.Place(id: id, rect: rect, isOpened: seat.isOpened)
        }
        let order = ClipChoice.order(places, in: window)
        guard rules.mayPlay else {
            for id in order { if let seat = seats[id], seat.isAlone, !seat.hasPicture, seat.work == nil { showFirst(seat) } }
            return
        }
        if memory < wholeMemory, now >= warnedAt + Seconds.quiet {
            memory = min(wholeMemory, memory + wholeMemory / 8)
            warnedAt = now
        }
        let chosen = choice(order)
        for (id, seat) in seats where seat.isPlaying && !chosen.contains(id) { stop(seat) }
        let new = chosen.compactMap { seats[$0] }.filter { !$0.isPlaying }
        for (rank, seat) in new.enumerated() { start(seat, now, after: Double(rank) * Seconds.between) }
    }

    /// The first ones, as far as the memory goes, and one at least.
    private func choice(_ order: [Int]) -> [Int] {
        let rates = seats.values.filter { !$0.isKept }.compactMap { $0.reel?.rate }
        let rate = rates.isEmpty ? 12 : rates.reduce(0, +) / Double(rates.count)
        let mostAnew = ClipLimits.most(cost: cost, rate: rate, ceiling: ceiling)
        var chosen: [Int] = [], sum = 0, anew = 0
        for id in order where chosen.count < ceiling {
            guard let seat = seats[id] else { continue }
            let size = seat.size ?? ClipLimits.guess, isAnew = seat.size != nil && !seat.isKept
            guard chosen.isEmpty || sum + size <= memory && !(isAnew && anew >= mostAnew) else { continue }
            chosen.append(id)
            sum += size
            if isAnew { anew += 1 }
        }
        return chosen
    }

    // MARK: One clip

    private func start(_ seat: ClipSeat, _ now: Double, after wait: Double) {
        stop(seat)
        seat.isPlaying = true
        seat.dueAt = now + wait
        load(seat) { [weak self] seat, reel in
            guard let self else { return }
            let all = reel.count * reel.bytes
            seat.isKept = ClipLimits.keeps(all, of: self.memory)
            // Of the others the one that is seen is held, too.
            seat.size = seat.isKept ? all : (ClipLimits.ahead + 1) * reel.bytes
            seat.openedAt = self.lastTick ?? now
            seat.reel = reel
        }
    }

    /// Nothing may move, and this one is not seen at all without its first picture.
    private func showFirst(_ seat: ClipSeat) {
        stop(seat)
        load(seat) { [weak self, desk] seat, reel in
            let turn = seat.turn
            self?.underWay += 1
            Task { [weak self, weak seat] in
                defer { self?.underWay -= 1 }
                let strip = await desk.draw(reel, from: 0, count: 1)
                guard let self, let seat, seat.turn == turn, let picture = strip.pictures.first else { return }
                self.show(seat, picture)
                self.stop(seat)
                self.run()
            }
        }
    }

    private func load(_ seat: ClipSeat, _ then: @escaping @MainActor (ClipSeat, ClipReel) -> Void) {
        guard let ref = seat.ref else { return }
        let turn = seat.turn, mayFetch = rules.mayFetch(isOpened: seat.isOpened), canPlay = rules.mayPlay
        underWay += 1
        seat.work = Task { [weak self, weak seat, film, desk] in
            defer { self?.underWay -= 1 }
            let data = await film(ref, mayFetch)
            guard let self, let seat, seat.turn == turn else { return }
            guard let data else { return self.rest(seat, for: mayFetch ? Seconds.failed : Seconds.sparing) }
            let reel = await desk.open(data)
            guard seat.turn == turn else { return }
            guard let reel else {
                self.drop(ref)
                return self.rest(seat, for: .infinity)
            }
            // A single picture is no better than the still.
            guard reel.count > 1 || seat.isAlone && !canPlay else { return self.rest(seat, for: .infinity) }
            then(seat, reel)
        }
    }

    private func step(_ seat: ClipSeat, _ now: Double) {
        guard let reel = seat.reel else { return }
        if !seat.hasBegun, canBegin(seat, reel, now) { seat.hasBegun = true }
        var due: ClipPicture?
        while seat.hasBegun, now >= seat.dueAt, let picture = seat.pictures[seat.next] {
            seat.dueAt = (now - seat.dueAt > Seconds.late ? now : seat.dueAt) + picture.seconds
            if !seat.isKept { seat.pictures[seat.next] = nil }
            seat.next = (seat.next + 1) % reel.count
            due = picture
        }
        if let due { show(seat, due) }
        draw(seat, reel)
    }

    private func canBegin(_ seat: ClipSeat, _ reel: ClipReel, _ now: Double) -> Bool {
        guard seat.pictures[seat.next] != nil else { return false }
        if !seat.isKept { return true }
        let have = seat.pictures.count, pace = (now - seat.openedAt) / Double(have)
        return ClipLimits.canBegin(have: have, of: reel.count, pace: pace, left: reel.count - seat.next, rate: reel.rate)
    }

    /// The next few of them. All clips take turns.
    private func draw(_ seat: ClipSeat, _ reel: ClipReel) {
        let have = seat.pictures.count, from: Int, count: Int
        if seat.isKept {
            from = have
            count = min(ClipLimits.ahead, reel.count - have)
        } else {
            from = (seat.next + have) % reel.count
            count = have <= ClipLimits.ahead / 2 ? min(ClipLimits.ahead, reel.count) - have : 0
        }
        guard !seat.isDrawing, count > 0 else { return }
        seat.isDrawing = true
        let turn = seat.turn
        underWay += 1
        Task(priority: .utility) { [weak self, weak seat, desk] in
            defer { self?.underWay -= 1 }
            let strip = await desk.draw(reel, from: from, count: count)
            guard let self, let seat, seat.turn == turn else { return }
            seat.isDrawing = false
            guard !strip.pictures.isEmpty else {
                if let ref = seat.ref { self.drop(ref) }
                return self.rest(seat, for: .infinity)
            }
            for picture in strip.pictures { seat.pictures[picture.index] = picture }
            if !seat.isKept {
                self.cost = self.cost.map { $0 * 0.9 + strip.cost * 0.1 } ?? strip.cost
            } else if seat.pictures.count == reel.count {
                await desk.close(reel)
            }
        }
    }

    private func show(_ seat: ClipSeat, _ picture: ClipPicture) {
        seat.hasPicture = true
        seat.stage?.show(picture.image)
    }

    private func rest(_ seat: ClipSeat, for seconds: Double) {
        stop(seat)
        seat.retryAt = (lastTick ?? 0) + seconds
    }

    /// Its last picture stays, and all others go.
    private func stop(_ seat: ClipSeat) {
        guard seat.isPlaying || seat.work != nil else { return }
        seat.turn += 1
        seat.work?.cancel()
        seat.work = nil
        seat.isPlaying = false
        seat.isDrawing = false
        seat.hasBegun = false
        seat.pictures = [:]
        seat.reel = nil
    }

    private func empty(_ seat: ClipSeat) {
        seat.next = 0
        guard seat.hasPicture else { return }
        seat.hasPicture = false
        seat.stage?.clear()
    }
}

/// The one clock of all clips. It runs also while a finger moves a list.
@MainActor
final class ClipClock: NSObject {
    enum Pace {
        case none
        /// Nothing plays yet: it only looks whether a list has come to rest.
        case slow
        case quick
    }

    var pace = Pace.none { didSet { if pace != oldValue { follow() } } }
    private let beat: @MainActor (Double) -> Void
    private var link: CADisplayLink?

    init(_ beat: @escaping @MainActor (Double) -> Void) {
        self.beat = beat
        super.init()
    }

    private func follow() {
        guard pace != .none else {
            link?.invalidate()
            link = nil
            return
        }
        if link == nil {
            let new = CADisplayLink(target: self, selector: #selector(tick(_:)))
            new.add(to: .main, forMode: .common)
            link = new
        }
        // No clip has more than some twenty pictures a second.
        link?.preferredFrameRateRange = pace == .quick ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            : CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
    }

    @objc private func tick(_ link: CADisplayLink) { beat(link.targetTimestamp) }
}
