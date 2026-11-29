import AniLibertyKit

/// What «Ожидается сегодня» shows: the service's `today` bucket, minus everything that is not still ahead.
///
/// The owner's rule is narrower than "what airs today", and each half means something different:
/// `publishedReleaseEpisode == nil` keeps the entries whose episode has not been published yet, and
/// `fullSeasonIsReleased == false` keeps the ones that still have something left to wait for. Entries with a
/// released episode or a finished season are already covered by «Самое актуальное» and would only repeat it.
///
/// `release.isOngoing` is deliberately not consulted: the bucket is the service's calendar, not a list of
/// ongoing releases — two of the seven live `today` entries on 2026-11-29 were not marked ongoing, and
/// filtering on the flag would have dropped them. The service's order is kept as well: it is the service's
/// schedule, and re-sorting would invent an order the API never claimed.
enum TodayScheduleFilter {
    /// - Parameter entries: The `today` bucket exactly as the service sent it.
    /// - Returns: The releases still expected today, in the service's order.
    static func releases(from entries: [ScheduleEntry]) -> [Release] {
        entries
            .filter { $0.publishedReleaseEpisode == nil && !$0.fullSeasonIsReleased }
            .map(\.release)
    }
}
