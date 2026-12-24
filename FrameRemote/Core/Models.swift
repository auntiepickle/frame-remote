import Foundation

// What the frame says of itself. The names are its own JSON names. Every field is soft (Decoding.swift), but for the few
// without which the whole has no meaning. Encodable, so that the last state can be kept on the phone.

/// GET /state. A frame that is starting leaves most of it out.
struct FrameState: Codable, Sendable {
    @Soft var app: App? = nil
    @Soft var media: Media? = nil
    @Soft var pixel: Pixel? = nil
    @Soft var ambient: Ambient? = nil
    @Soft var capabilities: Capabilities? = nil
    @Soft var progress: Waits? = nil
    @Soft var nowPlaying: NowPlaying? = nil
    @Soft var update: Update? = nil
    @Soft var config: Config? = nil

    /// The piece that the screen shows by itself: nil while the screen is off, while a note, music or a notice is over the piece,
    /// and while a move runs. Only then is the picture of the wall a picture of that piece. Not to be asked of a kept state,
    /// which does not know about music.
    var pieceInSight: PieceKey? {
        guard let media, media.screenOn == true, media.notice == nil,
              app?.starting != true, pixel?.active != true, nowPlaying?.takeover?.showing != true else { return nil }
        if let move = media.move {
            // A step this app does not know may be one on the way.
            guard let step = move.state, [.up, .failed, .over].contains(step) else { return nil }
        }
        return media.current?.key
    }

    struct App: Codable, Sendable {
        @Soft var version: String? = nil
        @Soft var name: String? = nil
        @Soft var pinSet: Bool? = nil
        @Soft var setupPending: Bool? = nil
        @Soft var starting: Bool? = nil
        @Soft var phase: String? = nil
        /// These two only from a frame that is new enough; what it can do goes by `can`, never by its version.
        @Soft var id: String? = nil
        @SoftList var can: [String]? = nil
    }

    struct Media: Codable, Sendable {
        @Soft var screenOn: Bool? = nil
        /// How many pieces can come up; 0: nothing hangs.
        @Soft var rotationAssets: Int? = nil
        /// -1: not by the clock.
        @Soft var nextRotationInSeconds: Double? = nil
        @Soft var current: Current? = nil
        @Soft var upNext: Brief? = nil
        @Soft var move: Move? = nil
        @Soft var game: Game? = nil
        @Soft var history: History? = nil
        @Soft var playlist: Hanging? = nil
        /// The frame's own message over the art. Only whether there is one matters here.
        @Soft var notice: JSONValue? = nil
    }

    struct Current: Codable, Sendable {
        var key: PieceKey
        @Soft var title: String? = nil
        @Soft var originalFileName: String? = nil
        @Soft var album: String? = nil
        @Soft var gallery: String? = nil
        @Soft var medium: String? = nil
        @Soft var byHand: Bool? = nil
        @Soft var games: Bool? = nil
        @SoftList var caps: [String]? = nil
        @Soft var mtime: Double? = nil
        @Soft var favourite: Bool? = nil
        @Soft var less: Bool? = nil
        @Soft var hidden: Bool? = nil
        @Soft var hold: Hold? = nil
        /// "piece": somebody has set it; "scene": the piece brings it along.
        @Soft var holdSource: String? = nil
        @Soft var holdText: String? = nil
        @Soft var whenText: String? = nil
        @Soft var credit: Credit? = nil
        @Soft var filter: FilterNow? = nil

        var isGame: Bool { Piece.countsAsGame(games: games, caps: caps) }
    }

    struct Brief: Codable, Sendable {
        var key: PieceKey
        @Soft var title: String? = nil
        @Soft var type: String? = nil
        @Soft var thumb: String? = nil
        @Soft var favourite: Bool? = nil
    }

    /// The last thing somebody asked for that changes what hangs. The answer to a change has it as well, still without a step.
    struct Move: Codable, Sendable {
        enum Step: String, Codable, Sendable { case asked, waiting, building, up, failed, over }
        /// Only grows, also when the frame starts again.
        var id: Int
        @Soft var action: String? = nil
        /// nil: the frame does not know yet which piece it will be.
        @Soft var key: PieceKey? = nil
        @Soft var title: String? = nil
        @Soft var thumb: String? = nil
        @Soft var favourite: Bool? = nil
        /// nil also for a step this app does not know.
        @Soft var state: Step? = nil
        @Soft var error: String? = nil
    }

    struct Game: Codable, Sendable {
        @Soft var games: Int? = nil
        @Soft var done: Int? = nil
        @Soft var leftSeconds: Int? = nil
    }

    struct History: Codable, Sendable {
        @Soft var back: Int? = nil
        @Soft var forward: Int? = nil
    }

    struct Hanging: Codable, Sendable {
        @SoftList var selected: [String]? = nil
        @Soft var intervalMinutes: Double? = nil
        @Soft var shuffleMode: String? = nil
    }

    struct FilterNow: Codable, Sendable {
        @Soft var id: String? = nil
        @Soft var name: String? = nil
        @Soft var scope: String? = nil
        @Soft var note: String? = nil
    }

    /// What was put over the art, a note mostly.
    struct Pixel: Codable, Sendable {
        @Soft var active: Bool? = nil
        @Soft var text: String? = nil
        @Soft var style: String? = nil
        @Soft var effect: String? = nil
        /// -1: until it is taken down.
        @Soft var remainingSeconds: Int? = nil
    }

    struct Ambient: Codable, Sendable {
        struct Settings: Codable, Sendable {
            @Soft var autoBrightness: Bool? = nil
        }
        @Soft var available: Bool? = nil
        /// In percent; -1: this screen has no brightness to set.
        @Soft var panelBrightness: Int? = nil
        @Soft var settings: Settings? = nil
    }

    struct Capabilities: Codable, Sendable {
        @Soft var lightSensor: Bool? = nil
        @Soft var brightnessButton: Bool? = nil
    }

    struct Waits: Codable, Sendable {
        @Soft var busy: Bool? = nil
        @Soft var items: Lossy<Wait>? = nil
    }

    struct Wait: Codable, Sendable {
        @Soft var id: String? = nil
        @Soft var key: PieceKey? = nil
        @Soft var seconds: Int? = nil
        /// 0 to 1.
        @Soft var progress: Double? = nil
        @Soft var remainingSeconds: Int? = nil
    }

    struct NowPlaying: Codable, Sendable {
        struct Takeover: Codable, Sendable {
            @Soft var showing: Bool? = nil
        }
        @Soft var takeover: Takeover? = nil
    }

    struct Update: Codable, Sendable {
        @Soft var available: Bool? = nil
        @Soft var version: String? = nil
    }

    struct Config: Codable, Sendable {
        /// When the screen is off by itself, see `DarkHours`.
        @SoftList var quietHours: [String]? = nil
        /// The zone in which those hours count, as "Europe/Oslo". Empty: the frame has not been told.
        @Soft var timezone: String? = nil
    }

    /// For the phone's memory: without what somebody listens to, and without the words of a note.
    var forKeeping: FrameState {
        var kept = self
        kept.nowPlaying = nil
        kept.pixel?.text = nil
        return kept
    }
}

/// How long a piece stays up. All nil: the gallery's time.
struct Hold: Codable, Equatable, Sendable {
    @Soft var loops: Int? = nil
    @Soft var seconds: Int? = nil
    @Soft var games: Int? = nil
}

struct Credit: Codable, Equatable, Sendable {
    @Soft var title: String? = nil
    @Soft var artist: String? = nil
    @Soft var date: String? = nil
    @Soft var credit: String? = nil
    @Soft var licence: String? = nil
    @Soft var link: String? = nil
}

/// The answer to a change. `ok` false becomes FrameError.refused in the client, also with status 200.
struct Answer: Decodable, Sendable {
    @Soft var ok: Bool? = nil
    @Soft var msg: String? = nil
    @Soft var queued: Bool? = nil
    @Soft var favourite: Bool? = nil
    @Soft var less: Bool? = nil
    @Soft var hidden: Bool? = nil
    @Soft var move: FrameState.Move? = nil
}

struct Uploaded: Decodable, Sendable {
    struct Failed: Decodable, Sendable {
        @Soft var file: String? = nil
        @Soft var error: String? = nil
    }
    @SoftList var saved: [PieceKey]? = nil
    @SoftList var failed: [Failed]? = nil
    @Soft var album: String? = nil
    @Soft var msg: String? = nil
}
