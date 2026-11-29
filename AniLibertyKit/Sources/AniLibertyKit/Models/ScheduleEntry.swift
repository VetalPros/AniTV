import Foundation

/// One release in the airing schedule, with the episode the service published for it.
///
/// The schedule endpoint embeds a complete ``Release`` — the same object
/// `GET /anime/releases/latest` returns — so a schedule row can show a poster and a title
/// without a second request.
public struct ScheduleEntry: Sendable, Equatable, Decodable {
    /// The scheduled release with its metadata.
    public let release: Release
    /// `true` when every episode of the season has already been published.
    public let fullSeasonIsReleased: Bool
    /// Episode published on the scheduled day, or `nil` while the day has not arrived.
    public let publishedReleaseEpisode: Episode?
    /// Number of the next episode the service expects to publish.
    ///
    /// `nil` for a release whose season has finished: the live payload sends `null` there
    /// (release 10293 on 2026-11-29), so the field cannot be a plain `Int`.
    public let nextReleaseEpisodeNumber: Int?

    /// Keys of the entry payload after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case release
        case fullSeasonIsReleased
        case publishedReleaseEpisode
        case nextReleaseEpisodeNumber
    }

    /// Decodes an entry tolerantly: only the embedded release is required, so a missing
    /// flag or a malformed episode costs that field rather than the whole schedule.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        release = try container.decode(Release.self, forKey: .release)
        fullSeasonIsReleased = (try? container.decodeIfPresent(Bool.self, forKey: .fullSeasonIsReleased)) ?? false
        publishedReleaseEpisode = try? container.decodeIfPresent(Episode.self, forKey: .publishedReleaseEpisode)
        nextReleaseEpisodeNumber = try? container.decodeIfPresent(Int.self, forKey: .nextReleaseEpisodeNumber)
    }
}
