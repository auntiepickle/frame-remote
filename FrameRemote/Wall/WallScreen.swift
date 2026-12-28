import SwiftUI
import UIKit

/// A picture on the screen. Two are the same only if they are the same one: a new one is faded in.
struct WallImage: Identifiable, Equatable {
    let id: Int
    /// Which piece it shows.
    let key: PieceKey
    let image: UIImage
    /// The wall as it looked, with the panel's own dots and whatever lay around them.
    var isOfWall = false

    static func == (one: WallImage, other: WallImage) -> Bool { one.id == other.id }
}

/// The piece that should be on the screen, and all that its picture depends on.
struct WallWanted: Equatable {
    /// nil: nothing hangs, or it is not known what.
    var piece: WallPiece?
    var mtime: Double?
    /// Changes with whatever changes the look of the wall.
    var look = ""
    /// Something lies over the piece, and so over its picture.
    var isCovered = false
    var isWhole = true
    /// In dots; nil: as wide as an older frame sends it.
    var width: Int?
    /// Without a filter: for a frame that sends the wall only small, the piece's own picture will do.
    var isPlain = false
    /// The frame answers and its screen is on, so a new picture can be had.
    var canAsk = false
    /// A game is watched: its picture is asked for again and again.
    var isWatched = false
}

/// What the wall's screen shows. It runs behind the store on purpose: a new piece appears when its picture is there, and what was asked
/// for is held in front until it hangs.
@MainActor @Observable
final class WallScreen {
    private(set) var piece: WallPiece?
    private(set) var image: WallImage?
    private(set) var light: WallImage?
    private(set) var isWhole = true

    /// Held in front.
    private(set) var coming: WallPiece?
    private(set) var comingImage: WallImage?
    /// It hangs now, and grows into its place.
    private(set) var isSettling = false
    /// Another piece is on its way, or it hangs already and its picture is not here yet.
    private(set) var isWaiting = false
    private(set) var hasArrived = false

    private(set) var answer: WallAnswer?
    var isTrying = false
    var isSlow = false
    var darkUntil: Date?

    @ObservationIgnored private var look = ""
    @ObservationIgnored private var isCovered = false
    @ObservationIgnored private var count = 0
    /// Something was on its way, until then. What the wall's own clock hangs is not announced.
    @ObservationIgnored private var isAwaited = false
    @ObservationIgnored private var endedAt: Date?
    /// Somebody looks at this one: it stays in front when another one comes to the wall.
    @ObservationIgnored private var lookedAt: PieceKey?
    /// The piece after the one that was taken down: when it goes, too, the way back goes with it.
    @ObservationIgnored private var follower: PieceKey?
    /// When the hint for the first time was said, and whether it has come once more since.
    @ObservationIgnored private var tipAt: Date?
    @ObservationIgnored private var hasRepeatedTip = false

    // MARK: What hangs

    /// Runs as long as this is what is wanted: view and task end together.
    func hang(_ wanted: WallWanted, _ pictures: PictureStore, isReduced: Bool) async {
        guard let new = wanted.piece else {
            withAnimation(Motion.place(isReduced)) {
                piece = nil
                image = nil
                light = nil
                isWhole = true
                isWaiting = false
            }
            return
        }
        let wasCovered = isCovered
        isCovered = wanted.isCovered
        var known: Quality?
        if piece?.key != new.key {
            let wasAwaited = isAwaited && endedAt.map { $0.timeIntervalSinceNow > -3 } ?? true
            isAwaited = false
            if coming?.key == new.key, let held = comingImage {
                hasArrived = true
                isWaiting = false
                await settle(new, held, wanted, isReduced)
                known = .sharp
            } else {
                var first = await atHand(new.key, wanted.mtime, pictures)
                if first == nil, wanted.canAsk { first = await soft(.small, new.key, wanted, pictures) }
                if Task.isCancelled { return }
                // The first one is simply there.
                withAnimation(piece == nil ? nil : Motion.place(isReduced)) {
                    // Also when this very one hangs now, and there was no picture of it to grow into the wall.
                    if lookedAt == nil || coming?.key != lookedAt || coming?.key == new.key { letGo() }
                    isWaiting = false
                    show(new, first.map { next($0.image, new.key) }, wanted)
                }
                hasArrived = wasAwaited
                known = first?.quality
            }
            follow(new.key)
        } else {
            withAnimation(Motion.place(isReduced)) {
                piece = new
                isWhole = wanted.isWhole
            }
            // What lay over it is gone: the picture from before is at hand.
            if wasCovered, !wanted.isCovered, let before = pictures.held(.wall(new.key, stamp: "", width: nil)) {
                image = next(before, new.key)
            }
            known = image == nil ? nil : .sharp
        }
        await makeLight()
        for quality in [Quality.small, .tile] where wanted.canAsk && !wanted.isCovered && (known ?? .nothing) < quality {
            guard let better = await soft(quality, new.key, wanted, pictures) else { continue }
            image = next(better.image, new.key)
            await makeLight()
        }
        await sharpen(new.key, wanted, pictures)
    }

    /// The picture that was held in front grows into its place, and there the two change unseen.
    private func settle(_ new: WallPiece, _ held: WallImage, _ wanted: WallWanted, _ isReduced: Bool) async {
        withAnimation(Motion.place(isReduced)) {
            isSettling = true
            isWhole = wanted.isWhole
        }
        if !isReduced { try? await Task.sleep(for: .milliseconds(560)) }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            show(new, held, wanted)
            // Somebody may have gone on meanwhile, and then another one is held already.
            if coming?.key == new.key { letGo() }
        }
    }

    private func show(_ new: WallPiece, _ picture: WallImage?, _ wanted: WallWanted) {
        piece = new
        image = picture
        isWhole = wanted.isWhole
        look = ""
    }

    /// The wall as it is, sharp; for a game again 4 s after the last one came.
    private func sharpen(_ key: PieceKey, _ wanted: WallWanted, _ pictures: PictureStore) async {
        guard wanted.canAsk else { return }
        var misses = 0
        while !Task.isCancelled, look != wanted.look || wanted.isWatched {
            do {
                let new = try await pictures.load(.wall(key, stamp: wanted.look, width: wanted.width), isUrgent: true)
                if Task.isCancelled { return }
                let isOther = look != wanted.look
                image = next(new, key)
                look = wanted.look
                misses = 0
                if isOther { await makeLight() }
                if wanted.width == nil, wanted.isPlain { await takeOwn(key, wanted, pictures) }
                if wanted.isWatched { try await Task.sleep(for: .seconds(4)) }
            } catch {
                // The wall went on, or the link is weak. The next /state may change what is wanted, and then this ends.
                misses += 1
                if misses > 5 { return }
                do { try await Task.sleep(for: .seconds(misses < 3 ? 2 : 6)) } catch { return }
            }
        }
    }

    /// An older frame sends the wall no wider than 270 dots, so a picture that hangs as it is comes from the frame's collection.
    private func takeOwn(_ key: PieceKey, _ wanted: WallWanted, _ pictures: PictureStore) async {
        guard let own = try? await pictures.load(.page(key, t: PictureRef.stamp(wanted.mtime)), isUrgent: true), !Task.isCancelled,
              abs(own.size.width / max(own.size.height, 1) - 0.5625) < 0.01 else { return }
        image = next(own, key)
    }

    private func makeLight() async {
        guard let image, light?.id != image.id, let picture = image.image.cgImage else { return }
        guard let made = await Glow.light(of: picture), !Task.isCancelled else { return }
        light = WallImage(id: image.id, key: image.key, image: UIImage(cgImage: made))
    }

    // MARK: What comes

    /// `going` is the store's; nil: it is over, and `hang` has what hangs now. `key` is the piece to hold in front: the one that comes, or
    /// one that somebody looks at, also while another one comes.
    func hold(_ going: Going?, _ key: PieceKey?, _ known: Piece?, _ pictures: PictureStore, hanging: PieceKey?, isReduced: Bool) async {
        if let going {
            isAwaited = true
            endedAt = nil
            if case .failed = going.step { isWaiting = false } else { isWaiting = true }
        } else {
            endedAt = Date()
            // It came to nothing. Else `hang` is at work, and says when it is done.
            if hanging == nil || hanging == piece?.key { isWaiting = false }
        }
        // Nothing is to be held any more. What hangs now stays in front until its picture is in its place.
        var isOver = key == nil && (going != nil || coming?.key != hanging)
        let isAwaitedOne = going != nil && (key == nil || going?.key == key)
        if case .failed? = going?.step, isAwaitedOne { isOver = true }
        lookedAt = isAwaitedOne ? nil : key
        guard !isOver, let key, key != piece?.key else {
            if isOver || key != nil { withAnimation(Motion.words(isReduced)) { letGo() } }
            return
        }
        let title = isAwaitedOne ? going?.title : nil
        var new = WallWords.piece(key, title: title, known)
        // Deleted meanwhile: it keeps the name that it had.
        if known == nil, title == nil, let coming, coming.key == key { new = coming }
        if coming?.key != key {
            withAnimation(Motion.words(isReduced)) {
                letGo()
                coming = new
            }
        } else if coming != new {
            coming = new
        }

        let t = PictureRef.stamp(known?.mtime)
        var quality = comingImage == nil ? Quality.nothing : .tile
        if comingImage == nil, let first = await atHand(key, known?.mtime, pictures) {
            // Only the wall's own picture is as good as this one, for a piece that moves.
            put(first.image, key, isReduced, isOfWall: first.quality == .sharp)
            quality = first.quality
        }
        let all: [(ref: PictureRef, quality: Quality)] = [(.small(key, t: t), .small), (.tile(key, t: t), .tile),
                                                          (.page(key, t: t), .sharp)]
        for (ref, its) in all where quality < its {
            for _ in 0..<3 {
                guard let new = try? await pictures.load(ref, isUrgent: true) else { break }
                guard let wait = pictures.pendingFor(ref) else {
                    put(new, key, isReduced)
                    break
                }
                // It stands for one that is still being drawn.
                do { try await Task.sleep(for: .seconds(max(1, wait))) } catch { return }
            }
            if Task.isCancelled { return }
        }
    }

    private func put(_ new: UIImage, _ key: PieceKey, _ isReduced: Bool, isOfWall: Bool = false) {
        guard !Task.isCancelled, coming?.key == key, !isSettling else { return }
        withAnimation(Motion.words(isReduced)) { comingImage = next(new, key, isOfWall: isOfWall) }
    }

    private func letGo() {
        coming = nil
        comingImage = nil
        isSettling = false
    }

    // MARK: Pictures

    /// The picture of this very piece, if it is on the screen: held in front, or on the wall.
    func picture(of key: PieceKey) -> WallImage? {
        if let comingImage, comingImage.key == key { return comingImage }
        return image.flatMap { $0.key == key ? $0 : nil }
    }

    private enum Quality: Int, Comparable {
        case nothing, small, tile, sharp
        static func < (one: Quality, other: Quality) -> Bool { one.rawValue < other.rawValue }
    }

    /// The best one that is on the phone.
    private func atHand(_ key: PieceKey, _ mtime: Double?, _ pictures: PictureStore) async -> (image: UIImage, quality: Quality)? {
        let t = PictureRef.stamp(mtime)
        let all: [(ref: PictureRef, quality: Quality)] = [(.wall(key, stamp: "", width: nil), .sharp), (.page(key, t: t), .sharp),
                                                          (.tile(key, t: t), .tile), (.small(key, t: t), .small)]
        for one in all where pictures.pendingFor(one.ref) == nil {
            if let image = pictures.exact(one.ref) { return (image, one.quality) }
        }
        for one in all where pictures.pendingFor(one.ref) == nil {
            if let image = await pictures.kept(one.ref) { return (image, one.quality) }
        }
        // In place of the small one, which the next is asked for in any case.
        return pictures.softened(.small(key, t: t)).map { (image: $0, quality: Quality.small) }
    }

    /// A small one from the frame, which is there soon. nil also while the frame is still drawing it.
    private func soft(_ quality: Quality, _ key: PieceKey, _ wanted: WallWanted,
                      _ pictures: PictureStore) async -> (image: UIImage, quality: Quality)? {
        let t = PictureRef.stamp(wanted.mtime)
        let ref = quality == .small ? PictureRef.small(key, t: t) : .tile(key, t: t)
        guard let image = try? await pictures.load(ref, isUrgent: true), pictures.pendingFor(ref) == nil,
              !Task.isCancelled else { return nil }
        return (image, quality)
    }

    private func next(_ image: UIImage, _ key: PieceKey, isOfWall: Bool = false) -> WallImage {
        count += 1
        return WallImage(id: count, key: key, image: image, isOfWall: isOfWall)
    }

    // MARK: Answers

    func say(_ kind: WallAnswer.Kind) {
        answer = WallAnswer(kind: kind)
        follower = nil
        if kind == .tip { tipAt = Date() }
    }

    /// Something opens over the wall, and the hint goes: there is no picture to be tapped. True: hardly anybody can have read it, and it
    /// may come back, once, when the wall is alone again.
    func opensOverTip(at date: Date = Date()) -> Bool {
        guard answer?.kind == .tip else { return false }
        answer = nil
        guard !hasRepeatedTip, let tipAt, date.timeIntervalSince(tipAt) < WallScreen.tipSeconds else { return false }
        hasRepeatedTip = true
        return true
    }

    private static let tipSeconds = 4.0

    func forgetAnswer() { answer = nil }

    /// The first seconds are over.
    func answerIsOld() {
        guard let old = answer else { return }
        if case .takenDown = old.kind { answer?.isNew = false } else { answer = nil }
    }

    func arrivalIsOld() { hasArrived = false }

    private func follow(_ key: PieceKey) {
        guard case .takenDown(let gone)? = answer?.kind, gone.key != key else { return }
        if follower == nil { follower = key } else if follower != key { answer = nil }
    }
}
