import Foundation

/// Where playback of one episode stopped, as persisted between launches.
///
/// The player writes a value every few seconds; the release detail screen then asks
/// ``isResumable`` whether offering «Продолжить» makes sense. The type is `Codable` so
/// ``PlaybackProgressStore`` can keep it as one JSON object per release.
public struct PlaybackProgress: Sendable, Codable, Equatable {
    /// Position, in seconds, below which a resume prompt is pointless.
    ///
    /// Anything in the first seconds of an episode is almost certainly an accidental
    /// tap, not a deliberate stop, so resuming there only annoys the viewer.
    public static let minimumResumableOffset: Double = 15

    /// Distance from the end, in seconds, below which the episode counts as finished.
    ///
    /// Offering to resume into the credits is worse than restarting from the beginning,
    /// so a position this close to the end is not resumable.
    public static let minimumRemainingSeconds: Double = 30

    /// Alias of the release the episode belongs to, e.g. `mezametara-saikyou-soubi`.
    public let releaseAlias: String
    /// Identifier of the episode, matching ``Episode/id``.
    public let episodeID: UUID
    /// Playback position in seconds from the start of the episode.
    public let position: Double
    /// Episode duration in seconds, or `nil` when the API did not publish one.
    public let duration: Double?
    /// Moment the position was recorded, used to break ties between devices.
    public let updatedAt: Date
    /// Title of the release, so a «Продолжить просмотр» card needs no extra request.
    ///
    /// Optional because payloads written by earlier versions of the kit carry no title;
    /// a record without one is still perfectly valid, the card just has less to show.
    public let releaseTitle: String?
    /// Absolute URL of the release poster, for the same card.
    ///
    /// Optional for the same reason as ``releaseTitle``: legacy payloads do not have it.
    public let posterURL: URL?
    /// One-based number of the episode inside the release, when the caller knew it.
    ///
    /// The player has the ``Episode`` at hand and can pass `ordinal`; a legacy record
    /// leaves it `nil`, and the card falls back to the position alone.
    public let episodeOrdinal: Int?

    /// Creates a progress value.
    ///
    /// The card metadata is optional, so existing call sites that only report a position keep
    /// compiling: every parameter after `updatedAt` has a default of `nil`.
    ///
    /// - Parameters:
    ///   - releaseAlias: Alias of the release the episode belongs to.
    ///   - episodeID: Identifier of the episode.
    ///   - position: Playback position in seconds.
    ///   - duration: Episode duration in seconds; `nil` when unknown.
    ///   - updatedAt: Moment the position was recorded; defaults to now.
    ///   - releaseTitle: Russian title of the release; defaults to `nil`.
    ///   - posterURL: Absolute poster URL of the release; defaults to `nil`.
    ///   - episodeOrdinal: One-based episode number; defaults to `nil`.
    public init(
        releaseAlias: String,
        episodeID: UUID,
        position: Double,
        duration: Double?,
        updatedAt: Date = .now,
        releaseTitle: String? = nil,
        posterURL: URL? = nil,
        episodeOrdinal: Int? = nil
    ) {
        self.releaseAlias = releaseAlias
        self.episodeID = episodeID
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
        self.releaseTitle = releaseTitle
        self.posterURL = posterURL
        self.episodeOrdinal = episodeOrdinal
    }

    /// Seconds of playback left, or `nil` when the duration is unknown.
    ///
    /// The value is clamped at zero, so a position past the end reports no time left
    /// instead of a negative number.
    public var remainingSeconds: Double? {
        guard let duration else {
            return nil
        }
        return max(0, duration - position)
    }

    /// Whether the episode should be offered as «Продолжить».
    ///
    /// The rules are deliberately conservative:
    /// * the position must reach ``minimumResumableOffset``, so the first seconds are
    ///   never resumed;
    /// * when the duration is known, at least ``minimumRemainingSeconds`` of the episode
    ///   must remain, so the credits are never resumed;
    /// * when the duration is unknown, only the lower bound applies.
    ///
    /// A progress that fails these rules is still stored: the viewer may have stopped it
    /// deliberately, and the app can offer «Смотреть» from the beginning instead.
    public var isResumable: Bool {
        guard position >= Self.minimumResumableOffset else {
            return false
        }
        guard let duration else {
            return true
        }
        return duration - position >= Self.minimumRemainingSeconds
    }
}
