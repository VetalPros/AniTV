import Foundation

/// Period filter of `GET /api/v1/accounts/users/me/views/history` (`f[period]`).
///
/// The periods follow the service's UTC calendar, not the device's: «today» is the service's today.
public enum WatchHistoryPeriod: String, Sendable, CaseIterable {
    /// The service's current UTC day.
    case today
    /// The service's previous UTC day.
    case yesterday
    /// Today and the six days before it.
    case week
    /// Today and the twenty-nine days before it.
    case month
}

/// Status filter of `GET /api/v1/accounts/users/me/views/history` (`f[status]`).
public enum WatchHistoryStatus: String, Sendable, CaseIterable {
    /// Episodes that were started and not finished.
    case unwatched
    /// Episodes the service considers finished.
    case watched
}

/// One entry of the user's viewing history.
///
/// The payload is the progress row (``EpisodeWatchView``) with the episode and its release embedded,
/// which is exactly what a «Продолжить просмотр» rail needs without a second request.
public struct WatchHistoryEntry: Sendable, Equatable, Decodable {
    /// Keys this type reads on top of the flat progress row.
    private enum CodingKeys: String, CodingKey {
        case releaseEpisode
    }

    /// The flat progress row: position, status, timestamp, episode identifier.
    public let view: EpisodeWatchView
    /// The episode with its release, when the service embedded it.
    public let releaseEpisode: WatchHistoryEpisode?

    /// Decodes the progress fields from the same object that carries the episode.
    ///
    /// - Parameter decoder: Decoder positioned on one element of `data`.
    /// - Throws: `DecodingError` when the progress fields are missing.
    public init(from decoder: any Decoder) throws {
        view = try EpisodeWatchView(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        releaseEpisode = try? container.decodeIfPresent(WatchHistoryEpisode.self, forKey: .releaseEpisode)
    }
}

/// The episode embedded in a history entry.
///
/// `ordinal` is a `Double` because the service documents fractional numbers (a `12.5` special), which
/// the player's `Episode` model — an `Int` — would refuse.
public struct WatchHistoryEpisode: Sendable, Equatable, Decodable {
    /// Identifier of the release episode.
    public let id: String
    /// Number of the episode inside the release; may be fractional.
    public let ordinal: Double
    /// Episode title, when the service publishes one.
    public let name: String?
    /// Episode duration in seconds, when the embedded episode carries one.
    ///
    /// The history row has no duration of its own, so this keeps a local record's duration when a
    /// merge needs one.
    public let duration: Double?
    /// The release the episode belongs to, when embedded.
    public let release: WatchHistoryRelease?
}

/// The release embedded in a history entry: only the fields a history card needs.
public struct WatchHistoryRelease: Sendable, Equatable, Decodable {
    /// Keys after `.convertFromSnakeCase`: `poster` is an object, not a `posterURL` string.
    private enum CodingKeys: String, CodingKey {
        case id
        case alias
        case name
        case poster
    }

    /// Numeric identifier of the release.
    public let id: Int
    /// URL slug of the release, which the detail screen accepts.
    public let alias: String
    /// Titles of the release, when the service sends them.
    public let name: Release.Name?
    /// Absolute poster URL, preferring the optimised variant; `nil` when the release has none.
    public let posterURL: URL?

    /// Decodes the embedded release, tolerating a missing title or poster.
    ///
    /// - Parameter decoder: Decoder positioned on the release object.
    /// - Throws: `DecodingError` when the identity is missing.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        alias = try container.decode(String.self, forKey: .alias)
        name = try? container.decodeIfPresent(Release.Name.self, forKey: .name)
        if let picture = try? container.decode(Picture.self, forKey: .poster) {
            posterURL = ServiceURL.absoluteURL(from: picture.optimized?.src ?? picture.src)
        } else {
            posterURL = ServiceURL.absoluteURL(from: try? container.decode(String.self, forKey: .poster))
        }
    }
}

/// The counters the history envelope reports under `meta.counts`.
///
/// Each counter describes what would remain under the *other* filters: the period counters honour the
/// current status and search, the status counters honour the current period. They are how a history
/// screen draws its chips without asking the service per chip.
public struct WatchHistoryCounts: Sendable, Equatable, Decodable {
    /// Entries belonging to the service's today.
    public let today: Int?
    /// Entries belonging to the service's yesterday.
    public let yesterday: Int?
    /// Entries belonging to the last seven days.
    public let week: Int?
    /// Entries belonging to the last thirty days.
    public let month: Int?
    /// Episodes started and not finished.
    public let unwatched: Int?
    /// Episodes finished.
    public let watched: Int?
}

/// One page of the viewing history.
public struct WatchHistoryPage: Sendable, Equatable {
    /// Page size the history screen asks for when the caller does not care.
    public static let defaultLimit = 20
    /// Largest page size the paginated endpoints accept, shared with the catalogue.
    public static let maximumLimit = CatalogPage.maximumLimit

    /// Entries of this page, in the order the service returned them.
    public let entries: [WatchHistoryEntry]
    /// Counters for the history chips, when the service sent them.
    public let counts: WatchHistoryCounts?
    /// Total number of entries matching the filters.
    public let total: Int
    /// One-based number of this page.
    public let currentPage: Int
    /// Total number of pages the filters produce.
    public let totalPages: Int

    /// Whether a page after this one exists.
    public var hasNextPage: Bool {
        currentPage < totalPages
    }
}

extension WatchHistoryPage: Decodable {
    /// Wire keys of the envelope.
    private enum Keys: String, CodingKey {
        case data
        case meta
    }

    /// Wire keys of `meta`.
    private enum MetaKeys: String, CodingKey {
        case pagination
        case counts
    }

    /// Wire keys of `meta.pagination`; every field is optional on purpose.
    private enum PaginationKeys: String, CodingKey {
        case total
        case currentPage
        case totalPages
    }

    /// Decodes the `{ "data": […], "meta": { "pagination": …, "counts": … } }` envelope.
    ///
    /// The entries are required; pagination and counters are defensive, because a missing `meta`
    /// should cost the page numbers rather than the history.
    ///
    /// - Parameter decoder: Decoder positioned on the response body.
    /// - Throws: `DecodingError` when `data` is missing or an entry cannot be decoded.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        entries = try container.decode([WatchHistoryEntry].self, forKey: .data)

        let meta = try? container.nestedContainer(keyedBy: MetaKeys.self, forKey: .meta)
        counts = try? meta?.decodeIfPresent(WatchHistoryCounts.self, forKey: .counts)

        let pagination = try? meta?.nestedContainer(keyedBy: PaginationKeys.self, forKey: .pagination)
        total = (try? pagination?.decode(Int.self, forKey: .total)) ?? entries.count
        currentPage = (try? pagination?.decode(Int.self, forKey: .currentPage)) ?? 1
        totalPages = (try? pagination?.decode(Int.self, forKey: .totalPages)) ?? 1
    }
}
