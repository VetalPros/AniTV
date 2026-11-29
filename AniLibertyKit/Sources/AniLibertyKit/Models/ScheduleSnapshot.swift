import Foundation

/// The airing schedule the service reports for its own «today».
///
/// `GET /anime/schedule/now` answers three buckets — `today`, `tomorrow`, `yesterday` —
/// computed against the service's calendar, not the device's. The buckets are the API, so
/// the app must render them as they arrive instead of re-bucketing entries by
/// ``Episode/publishedAt``.
public struct ScheduleSnapshot: Sendable, Equatable {
    /// Releases the service schedules for its current day.
    public let today: [ScheduleEntry]
    /// Releases the service schedules for the next day.
    public let tomorrow: [ScheduleEntry]
    /// Releases the service scheduled for the previous day.
    public let yesterday: [ScheduleEntry]

    /// Creates a snapshot manually; the client always decodes it from the response.
    ///
    /// - Parameters:
    ///   - today: Entries for the service's current day.
    ///   - tomorrow: Entries for the next day.
    ///   - yesterday: Entries for the previous day.
    public init(today: [ScheduleEntry], tomorrow: [ScheduleEntry], yesterday: [ScheduleEntry]) {
        self.today = today
        self.tomorrow = tomorrow
        self.yesterday = yesterday
    }
}

extension ScheduleSnapshot: Decodable {
    /// Keys of the schedule payload after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case today
        case tomorrow
        case yesterday
    }

    /// Decodes the three buckets.
    ///
    /// A missing bucket becomes an empty list, so a partial answer costs one section of the
    /// screen; a bucket that is present but malformed still fails the payload.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        today = try container.decodeIfPresent([ScheduleEntry].self, forKey: .today) ?? []
        tomorrow = try container.decodeIfPresent([ScheduleEntry].self, forKey: .tomorrow) ?? []
        yesterday = try container.decodeIfPresent([ScheduleEntry].self, forKey: .yesterday) ?? []
    }
}
