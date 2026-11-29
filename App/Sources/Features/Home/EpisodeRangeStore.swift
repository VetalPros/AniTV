import AniLibertyKit

/// Session cache of the episode ranges the «Главная» caption panels show.
///
/// The catalogue and the feed return no episodes at all, and `episodes_total` is the **announced** count rather
/// than what is published, so the only honest source of «Серии: 1-9» is the release detail endpoint. A rail can
/// hold hundreds of cards, so the request budget is strict: **one detail request per release per app run**. The
/// first time a card is focused long enough for its panel to ask (the 400 ms dwell lives in ``RailInfoPanel``,
/// which cancels the wait when focus moves on), the store fetches the detail and keeps the min…max of
/// `episodes[].ordinal` for the rest of the session. Every later focus reads that answer.
///
/// A release with no published episodes, and a request that failed, are both remembered as "no range" for the
/// session: the panel then shows no «Серии» piece instead of guessing from the announced total. Concurrent asks
/// for the same release share one in-flight task, so the budget holds even when two rails point at one title.
actor EpisodeRangeStore {
    private let client: AniLibertyClient
    private var cache: [Int: CacheEntry] = [:]
    private var inFlight: [Int: Task<ClosedRange<Int>?, Never>] = [:]

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    /// Episode range of `release`, fetching its detail at most once per app run.
    ///
    /// - Parameter release: Card the panel is describing; only its identifier is used for the request.
    /// - Returns: The lowest and highest published `ordinal`, or `nil` when the release has none or the detail
    ///   could not be read.
    func range(for release: Release) async -> ClosedRange<Int>? {
        if let entry = cache[release.id] {
            return entry.range
        }
        if let task = inFlight[release.id] {
            return await task.value
        }

        let client = client
        let identifier = String(release.id)
        let task = Task<ClosedRange<Int>?, Never> {
            do {
                let detail = try await client.release(idOrAlias: identifier)
                let ordinals = detail.episodes.map(\.ordinal)
                guard let first = ordinals.min(), let last = ordinals.max() else {
                    return nil
                }
                return first ... last
            } catch {
                return nil
            }
        }
        inFlight[release.id] = task
        let range = await task.value
        inFlight[release.id] = nil
        cache[release.id] = CacheEntry(range: range)
        return range
    }

    private struct CacheEntry {
        let range: ClosedRange<Int>?
    }
}
