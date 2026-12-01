import Foundation

/// A franchise: the group the service uses to tie a series and its continuations, films and specials
/// together.
///
/// `GET /anime/franchises/release/{releaseId}` answers an **array** of franchises (empty for most
/// releases — verified 2026-12-01), while `GET /anime/franchises/{franchiseId}` answers one object in
/// the same shape. Each entry embeds the full ``Release``, so the related-releases rail can draw posters
/// and open another release page without a second request per part.
///
/// Decoding is tolerant: every aggregate is optional, and a franchise with a missing or malformed
/// `franchise_releases` list still decodes with an empty ``releases`` array. Callers must therefore
/// treat fewer than two parts as "no block" rather than as an error.
public struct Franchise: Sendable, Equatable, Identifiable, Decodable {
    /// One part of the franchise: the position in the series plus the embedded release.
    ///
    /// `release_id` is not decoded separately: the embedded release carries the same identifier, and
    /// using it removes a field that could disagree with the object next to it.
    public struct Entry: Sendable, Equatable, Identifiable, Decodable {
        /// Position of the part inside the franchise (`1` is the first); `nil` when the service omits it.
        public let sortOrder: Int?
        /// The full release, as the catalogue returns it (no episodes, no members).
        public let release: Release

        /// Numeric identifier of the release.
        public var releaseID: Int {
            release.id
        }

        /// Identity of the part; the release identifier is unique inside a franchise.
        public var id: Int {
            releaseID
        }
    }

    /// Identifier of the franchise (a UUID string on the wire).
    public let id: String
    /// Name of the franchise, for example `"Клинок, рассекающий демонов"`.
    public let name: String
    /// English name of the franchise, when the service knows one.
    public let nameEnglish: String?
    /// Year the franchise started, when known.
    public let firstYear: Int?
    /// Year of the latest part, when known.
    public let lastYear: Int?
    /// Announced number of episodes across the franchise, when the service counts them.
    public let totalEpisodes: Int?
    /// Total runtime across the franchise in seconds, when the service counts it.
    public let totalDurationInSeconds: Int?
    /// Parts of the franchise, ordered by ``Entry/sortOrder`` with unordered parts last.
    public let releases: [Entry]

    /// Keys of the franchise after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case nameEnglish
        case firstYear
        case lastYear
        case totalEpisodes
        case totalDurationInSeconds
        case releases = "franchiseReleases"
    }

    /// Decodes a franchise, never failing on a single unusable aggregate.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        nameEnglish = try? container.decodeIfPresent(String.self, forKey: .nameEnglish)
        firstYear = try? container.decodeIfPresent(Int.self, forKey: .firstYear)
        lastYear = try? container.decodeIfPresent(Int.self, forKey: .lastYear)
        totalEpisodes = try? container.decodeIfPresent(Int.self, forKey: .totalEpisodes)
        totalDurationInSeconds = try? container.decodeIfPresent(Int.self, forKey: .totalDurationInSeconds)
        let entries = (try? container.decodeIfPresent([Entry].self, forKey: .releases)) ?? []
        releases = entries.sorted { lhs, rhs in
            let left = lhs.sortOrder ?? Int.max
            let right = rhs.sortOrder ?? Int.max
            return left == right ? lhs.releaseID < rhs.releaseID : left < right
        }
    }

    /// Number of parts the rail can draw.
    public var partCount: Int {
        releases.count
    }

    /// Whether the franchise has enough parts for a related-releases block (two or more).
    public var hasSeveralParts: Bool {
        releases.count > 1
    }

    /// Years the franchise spans, taken from its own aggregates and falling back to the parts.
    ///
    /// The service usually fills both years in; a franchise that does not is dated by the earliest and
    /// latest `year` of the embedded releases instead, so the summary line can still be drawn.
    public var yearRange: ClosedRange<Int>? {
        let releaseYears = releases.compactMap(\.release.year)
        guard let first = firstYear ?? releaseYears.min(),
              let last = lastYear ?? releaseYears.max(),
              first <= last
        else {
            return nil
        }
        return first ... last
    }

    /// Episode count for the summary line: the franchise aggregate, or the sum of the parts.
    public var episodeCount: Int? {
        if let totalEpisodes, totalEpisodes > 0 {
            return totalEpisodes
        }
        let perPart = releases.compactMap(\.release.episodesTotal)
        guard !perPart.isEmpty else { return nil }
        let sum = perPart.reduce(0, +)
        return sum > 0 ? sum : nil
    }

    /// Runtime for the summary line in seconds, taken from the franchise aggregate.
    ///
    /// The service also sends a pre-formatted `total_duration` string («1 день 8 часов 7 минут»), but
    /// it is localised into Russian by the service and cannot follow the app's language, so the client
    /// composes the line from the seconds instead.
    public var durationSeconds: Int? {
        guard let totalDurationInSeconds, totalDurationInSeconds > 0 else {
            return nil
        }
        return totalDurationInSeconds
    }
}
