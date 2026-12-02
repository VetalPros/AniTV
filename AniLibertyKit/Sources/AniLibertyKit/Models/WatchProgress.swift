import Foundation

/// One progress record as `GET /api/v1/accounts/users/me/views/timecodes` sends it.
///
/// That endpoint answers a compact positional triple — `["<episode uuid>", 743.5, true]` — instead of
/// an object, so the type decodes positionally and gives the three positions their names. The same
/// data comes back as an object from the release and episode endpoints, which is
/// ``EpisodeWatchView``.
public struct WatchTimecode: Sendable, Equatable, Decodable {
    /// Identifier of the release episode, which is what the service keys progress by.
    public let releaseEpisodeID: String
    /// Where playback stopped, in seconds from the start of the episode.
    public let time: Double
    /// Whether the service considers the episode finished.
    public let isWatched: Bool

    /// Creates a record; used by tests and by the batching layer before it encodes a write.
    ///
    /// - Parameters:
    ///   - releaseEpisodeID: Identifier of the release episode.
    ///   - time: Position in seconds.
    ///   - isWatched: Whether the episode is finished.
    public init(releaseEpisodeID: String, time: Double, isWatched: Bool) {
        self.releaseEpisodeID = releaseEpisodeID
        self.time = time
        self.isWatched = isWatched
    }

    /// Decodes the positional `[uuid, time, is_watched]` triple.
    ///
    /// - Parameter decoder: Decoder positioned on one element of the answer array.
    /// - Throws: `DecodingError` when the triple does not have the documented shape.
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        releaseEpisodeID = try container.decode(String.self)
        time = try container.decode(Double.self)
        isWatched = try container.decode(Bool.self)
    }
}

/// One element of the body `POST /api/v1/accounts/users/me/views/timecodes` accepts.
///
/// The episode identifier stays a `String` on purpose: the service validates it, and a caller that
/// holds a malformed identifier (a diagnostic run, an import of old data) should be able to see the
/// service's answer instead of a local `UUID` failure.
public struct WatchTimecodeUpdate: Sendable, Equatable, Encodable {
    /// Identifier of the release episode, as it came from the release detail payload.
    public let releaseEpisodeID: String
    /// Position in seconds from the start of the episode.
    public let time: Double
    /// Whether the episode is finished.
    public let isWatched: Bool

    /// Keys of the wire body; the encoder is plain, so snake case is spelled out here.
    private enum CodingKeys: String, CodingKey {
        case time
        case isWatched = "is_watched"
        case releaseEpisodeID = "release_episode_id"
    }

    /// Creates an update from a wire identifier.
    ///
    /// - Parameters:
    ///   - releaseEpisodeID: Identifier of the release episode.
    ///   - time: Position in seconds.
    ///   - isWatched: Whether the episode is finished.
    public init(releaseEpisodeID: String, time: Double, isWatched: Bool) {
        self.releaseEpisodeID = releaseEpisodeID
        self.time = time
        self.isWatched = isWatched
    }

    /// Creates an update from the typed identifier the release payload carries.
    ///
    /// - Parameters:
    ///   - episodeID: Identifier of the release episode.
    ///   - time: Position in seconds.
    ///   - isWatched: Whether the episode is finished.
    public init(episodeID: UUID, time: Double, isWatched: Bool) {
        self.init(releaseEpisodeID: episodeID.uuidString.lowercased(), time: time, isWatched: isWatched)
    }
}

/// One progress record as an object: the shape the release, episode and history endpoints use.
///
/// `id` and `updatedAt` are optional because the history envelope and the per-episode endpoint are
/// documented separately and the service has not always filled every key.
public struct EpisodeWatchView: Sendable, Equatable, Decodable {
    /// Identifier of the view row, when the service sends one.
    public let id: Int?
    /// Position in seconds from the start of the episode.
    public let time: Double
    /// Whether the episode is finished.
    public let isWatched: Bool
    /// When the service last stored this record.
    public let updatedAt: Date?
    /// Identifier of the release episode.
    public let releaseEpisodeID: String

    /// Keys after `.convertFromSnakeCase`: `release_episode_id` becomes `releaseEpisodeId`, while the
    /// property spells the acronym out.
    private enum CodingKeys: String, CodingKey {
        case id
        case time
        case isWatched
        case updatedAt
        case releaseEpisodeID = "releaseEpisodeId"
    }
}
