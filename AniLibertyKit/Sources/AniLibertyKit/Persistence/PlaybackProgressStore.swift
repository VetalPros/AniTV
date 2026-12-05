import Foundation

/// Default ``PlaybackProgressStoring`` implementation backed by `UserDefaults`.
///
/// Every release owns one key, and that key holds a JSON array of episode records. Keeping
/// the whole release in one slot means forgetting a title is a single `removeObject`, and
/// the array stays small: a release has as many entries as episodes the viewer has
/// actually started.
///
/// Keys written by earlier versions of the kit hold a single JSON object instead of an
/// array. Those payloads are still read (the object becomes the only record of the
/// release), and the next ``save(_:)`` rewrites the key in the array shape, so nothing is
/// lost during the upgrade.
///
/// Persistence is best effort by design: a value that cannot be encoded or decoded is
/// treated as missing rather than turning into a playback failure.
///
/// Payloads written by this version are arrays. A build of the kit from before per-episode
/// progress would read such a key as missing (and lose the resume prompt until the next
/// save), which is the price of keeping the format a plain `Codable` array.
///
/// The store is a `Sendable` value-like service rather than an actor: it keeps no mutable
/// state of its own and delegates thread safety to `UserDefaults`, which Apple documents as
/// thread-safe.
///
/// Which requirements this store answers itself: ``progress(forReleaseAlias:)``,
/// ``progress(forReleaseAlias:episodeID:)``, ``resumableProgress(forReleaseAlias:)``,
/// ``recentProgress(limit:)``, ``recentResumableProgress(limit:)``, ``recentWatchingProgress(limit:)``,
/// ``save(_:)`` and ``clearProgress(forReleaseAlias:)``. ``setEpisodeFinished(_:forReleaseAlias:episodeID:duration:)``
/// is left to the protocol's implementation on purpose: it is expressed through
/// `progress(forReleaseAlias:episodeID:)` and `save(_:)`, so the store's own storage format is the
/// only thing that reads and writes the record.
public final class PlaybackProgressStore: PlaybackProgressStoring {
    /// Prefix shared by every key the store writes.
    public static let keyPrefix = "tv.anitv.playbackProgress."

    /// Page size ``recentProgress(limit:)`` uses when the caller does not care.
    ///
    /// One screenful of a «Продолжить просмотр» rail: enough to fill the row without
    /// decoding the whole domain of a viewer who has been watching for years.
    public static let defaultRecentLimit = 20

    private let defaults: DefaultsBox

    /// Creates a store.
    ///
    /// - Parameter defaults: Domain to persist into — `.standard` in the app, a throwaway
    ///   suite in tests. The domain is injected so tests never touch the real one.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = DefaultsBox(defaults)
    }

    /// Key under which the progress of a release is stored.
    ///
    /// Exposed so tests and diagnostics can address the same slot the store uses.
    ///
    /// - Parameter alias: Alias of the release, e.g. `mezametara-saikyou-soubi`.
    /// - Returns: Key composed of ``keyPrefix`` and the alias.
    public static func storageKey(forReleaseAlias alias: String) -> String {
        keyPrefix + alias
    }

    /// Most recent progress stored for a release, resumable or not.
    ///
    /// "Most recent" is decided by ``PlaybackProgress/updatedAt``; when two records share a
    /// timestamp the one further into its episode wins, because it is the more informative
    /// resume point.
    ///
    /// A payload that is not valid JSON, or that matches neither the current array shape
    /// nor the legacy single-object shape, reads as `nil`; nothing is thrown and nothing is
    /// removed.
    ///
    /// - Parameter alias: Alias of the release.
    /// - Returns: The stored progress, or `nil`.
    public func progress(forReleaseAlias alias: String) async -> PlaybackProgress? {
        records(forReleaseAlias: alias).max(by: Self.isOlder)
    }

    /// Newest **resumable** progress stored for a release.
    ///
    /// The filter runs before the choice, not after it: a release whose newest record is a
    /// finished episode (or the first second of the next one, written by autoplay) still has a
    /// pause worth offering on an earlier episode. Taking the newest record and then rejecting
    /// it — which the protocol's default implementation does for single-record stores — is the
    /// regression this override fixes.
    ///
    /// Episode order is deliberately not consulted here: ``PlaybackProgress`` records know their
    /// ``PlaybackProgress/episodeOrdinal``, but not the length of the release, so a release
    /// screen that also has the episode list decides whether a pause sits behind an episode the
    /// viewer already finished (see `ReleaseDetailViewModel`).
    ///
    /// - Parameter alias: Alias of the release.
    /// - Returns: The newest record whose ``PlaybackProgress/isResumable`` holds, or `nil`.
    public func resumableProgress(forReleaseAlias alias: String) async -> PlaybackProgress? {
        records(forReleaseAlias: alias)
            .filter(\.isResumable)
            .max(by: Self.isOlder)
    }

    /// Progress stored for one specific episode of a release.
    ///
    /// - Parameters:
    ///   - alias: Alias of the release.
    ///   - episodeID: Identifier of the episode.
    /// - Returns: The record of that episode, or `nil` when it was never played.
    public func progress(forReleaseAlias alias: String, episodeID: UUID) async -> PlaybackProgress? {
        records(forReleaseAlias: alias)
            .filter { $0.episodeID == episodeID }
            .max(by: Self.isOlder)
    }

    /// Stores a progress value, upserting the record of its episode.
    ///
    /// Records of other episodes of the same release survive, and the key is rewritten in
    /// the current array shape even when it held the legacy single-object payload.
    ///
    /// Encoding failures are swallowed: a position that cannot be serialised (for example
    /// a non-finite number) is simply not persisted.
    ///
    /// - Parameter progress: Value recorded by the player.
    public func save(_ progress: PlaybackProgress) async {
        var stored = records(forReleaseAlias: progress.releaseAlias)
        stored.removeAll { $0.episodeID == progress.episodeID }
        stored.append(progress)

        guard let data = try? JSONEncoder().encode(stored) else {
            return
        }
        defaults.value.set(data, forKey: Self.storageKey(forReleaseAlias: progress.releaseAlias))
    }

    /// Forgets every stored record of a release.
    ///
    /// - Parameter alias: Alias of the release to forget.
    public func clearProgress(forReleaseAlias alias: String) async {
        defaults.value.removeObject(forKey: Self.storageKey(forReleaseAlias: alias))
    }

    /// Latest record of every release, newest first, at most `limit` entries.
    ///
    /// This is what a «Продолжить просмотр» rail needs: one entry per release, so a show
    /// the viewer has watched half of does not fill the row with every episode, and the
    /// order matches what was played last. Within a release the record is chosen the same
    /// way ``progress(forReleaseAlias:)`` chooses it.
    ///
    /// The persistence domain is enumerated **once** and the records are decoded from that
    /// snapshot, so the cost does not grow with one lookup per stored key. Payloads this
    /// version cannot read — corrupt JSON, an unknown shape — are skipped rather than
    /// failing the whole list.
    ///
    /// Finished episodes are included, exactly like ``progress(forReleaseAlias:)`` includes
    /// them: use ``recentResumableProgress(limit:)`` when only resumable entries belong on
    /// screen.
    ///
    /// - Parameter limit: Maximum number of releases to return; values below 1 answer `[]`.
    /// - Returns: The most recent record of each release with stored progress.
    public func recentProgress(limit: Int = PlaybackProgressStore.defaultRecentLimit) async -> [PlaybackProgress] {
        guard limit > 0 else {
            return []
        }
        return Array(latestRecords().prefix(limit))
    }

    /// Latest **resumable** record of every release, newest first, at most `limit` entries.
    ///
    /// The resumable filter runs **inside** the per-release choice, so a release whose newest
    /// record is a finished episode is still represented by its pause instead of disappearing
    /// from the rail. The result is ordered by the freshness of the record that was chosen, so
    /// the rail still reads "what was played last".
    ///
    /// - Parameter limit: Maximum number of releases to return; values below 1 answer `[]`.
    /// - Returns: The newest resumable record of each release.
    public func recentResumableProgress(
        limit: Int = PlaybackProgressStore.defaultRecentLimit
    ) async -> [PlaybackProgress] {
        guard limit > 0 else {
            return []
        }
        return Array(latestRecords(resumableOnly: true).prefix(limit))
    }

    /// One record per release for the «Продолжить просмотр» rail, most recently touched first.
    ///
    /// Two things differ from ``recentProgress(limit:)``, which the rail used before:
    ///
    /// * The record of a release is its newest **resumable** one when it has any, and its newest
    ///   record of any kind otherwise. A release watched to the end is therefore still a card —
    ///   with the finished record in it, so the card can say «просмотрено» — while a release left
    ///   on a pause shows the pause even when autoplay wrote the next episode's first second later.
    /// * The order is the freshness of the **release**, i.e. the latest ``PlaybackProgress/updatedAt``
    ///   across all of its records, not the freshness of the record chosen for the card. A card
    ///   showing a pause stands where the show was last touched.
    ///
    /// The persistence domain is enumerated once, like ``recentProgress(limit:)`` does, and a slot
    /// this version cannot read is skipped instead of failing the whole rail.
    ///
    /// - Parameter limit: Maximum number of releases to return; values below 1 answer `[]`.
    /// - Returns: One record per release with stored progress, ordered by the release's last touch.
    public func recentWatchingProgress(
        limit: Int = PlaybackProgressStore.defaultRecentLimit
    ) async -> [PlaybackProgress] {
        guard limit > 0 else {
            return []
        }

        struct Card {
            let record: PlaybackProgress
            let touchedAt: Date
        }

        let snapshot = defaults.value.dictionaryRepresentation()
        let cards: [Card] = snapshot.compactMap { key, value -> Card? in
            guard key.hasPrefix(Self.keyPrefix), let data = Self.data(from: value) else {
                return nil
            }
            let records = Self.decodeRecords(from: data)
            guard let touchedAt = records.map(\.updatedAt).max(),
                  let record = records.filter(\.isResumable).max(by: Self.isOlder)
                  ?? records.max(by: Self.isOlder)
            else {
                return nil
            }
            return Card(record: record, touchedAt: touchedAt)
        }

        let ordered = cards.sorted { lhs, rhs in
            if lhs.touchedAt != rhs.touchedAt {
                return lhs.touchedAt > rhs.touchedAt
            }
            if lhs.record.updatedAt != rhs.record.updatedAt {
                return Self.isNewer(lhs.record, rhs.record)
            }
            // The dictionary is unordered, so equal touches need a stable tie-break.
            return lhs.record.releaseAlias < rhs.record.releaseAlias
        }
        return ordered.prefix(limit).map(\.record)
    }

    /// Reads the persistence domain once and answers the newest record of each release.
    ///
    /// - Parameter resumableOnly: Whether a release is represented by its newest resumable
    ///   record rather than its newest record of any kind.
    private func latestRecords(resumableOnly: Bool = false) -> [PlaybackProgress] {
        let snapshot = defaults.value.dictionaryRepresentation()
        let latest = snapshot.compactMap { key, value -> PlaybackProgress? in
            guard key.hasPrefix(Self.keyPrefix), let data = Self.data(from: value) else {
                return nil
            }
            let records = Self.decodeRecords(from: data)
            let candidates = resumableOnly ? records.filter(\.isResumable) : records
            return candidates.max(by: Self.isOlder)
        }
        return latest.sorted(by: Self.isNewer)
    }

    /// Reads every record of a release, accepting both the current and the legacy shape.
    private func records(forReleaseAlias alias: String) -> [PlaybackProgress] {
        guard let data = defaults.value.data(forKey: Self.storageKey(forReleaseAlias: alias)) else {
            return []
        }
        return Self.decodeRecords(from: data)
    }

    /// Decodes one stored slot, accepting both the current and the legacy shape.
    ///
    /// Before per-episode progress the key held one object; it becomes the only record of
    /// the release. Anything else — junk, an array of numbers, a wrong shape — reads as no
    /// records at all.
    private static func decodeRecords(from data: Data) -> [PlaybackProgress] {
        if let records = try? JSONDecoder().decode([PlaybackProgress].self, from: data) {
            return records
        }
        if let single = try? JSONDecoder().decode(PlaybackProgress.self, from: data) {
            return [single]
        }
        return []
    }

    /// Bridges a `UserDefaults` snapshot value to `Data`.
    ///
    /// `dictionaryRepresentation()` bridges stored `Data` values either as `Data` or as
    /// `NSData`, depending on the platform, so both are accepted.
    private static func data(from value: Any) -> Data? {
        if let data = value as? Data {
            return data
        }
        if let data = value as? NSData {
            return data as Data
        }
        return nil
    }

    /// Orders records from the least to the most recent.
    private static func isOlder(_ lhs: PlaybackProgress, _ rhs: PlaybackProgress) -> Bool {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt < rhs.updatedAt
        }
        return lhs.position < rhs.position
    }

    /// Orders records from the most to the least recent.
    private static func isNewer(_ lhs: PlaybackProgress, _ rhs: PlaybackProgress) -> Bool {
        isOlder(rhs, lhs)
    }
}
