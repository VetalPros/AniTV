import AniLibertyKit
import Foundation

/// Session cache of the releases the «Продолжить просмотр» rail knows only by alias.
///
/// ``PlaybackProgressStore`` keys a record by the release's slug, while a rail draws ``Release`` values, so
/// every history card needs one `GET /anime/releases/{alias}`. The cache is an actor because those requests
/// run in parallel and the section may be revisited: the second visit repaints the rail without touching the
/// network, which is what keeps a tab switch from showing a spinner again.
///
/// It keeps the twelve most recently used releases — more than one screenful of cards — and never more, so a
/// long session cannot grow it without a bound.
actor ReleaseAliasCache {
    /// Releases the cache holds at once.
    static let capacity = 12
    /// Requests the rail may have on the wire at the same time.
    ///
    /// Twenty history records would otherwise become twenty parallel detail requests, which is not what a
    /// polite client does (AGENTS.md §2.5).
    static let maximumConcurrentRequests = 4

    private var releases: [String: Release] = [:]
    /// Aliases from the least to the most recently used; the head is what ``store(_:for:)`` evicts first.
    private var recency: [String] = []

    /// The cached release of `alias`, when it is still held. A hit counts as a use.
    ///
    /// - Parameter alias: Slug of the release.
    /// - Returns: The release, or `nil` when it has to be fetched.
    func cachedRelease(for alias: String) -> Release? {
        guard let release = releases[alias] else {
            return nil
        }
        touch(alias)
        return release
    }

    /// Stores `release`, evicting the least recently used entry when the cache is full.
    ///
    /// - Parameters:
    ///   - release: Release that was just fetched.
    ///   - alias: Slug it was fetched by.
    func store(_ release: Release, for alias: String) {
        releases[alias] = release
        touch(alias)
    }

    /// Marks `alias` as the most recent use and evicts whatever fell out of the window.
    private func touch(_ alias: String) {
        recency.removeAll { $0 == alias }
        recency.append(alias)
        while recency.count > Self.capacity {
            releases.removeValue(forKey: recency.removeFirst())
        }
    }
}

extension ReleaseAliasCache {
    /// Answer of ``resolve(_:using:)``: the releases, and what resolving them cost.
    struct Resolution {
        /// The resolved releases, keyed by alias; an alias that could not be fetched is absent.
        let releases: [String: Release]
        /// How many aliases had to be fetched; a cache hit costs nothing.
        let fetchedCount: Int
    }

    /// Resolves every alias, from the cache when possible and with a bounded number of requests otherwise.
    ///
    /// At most ``maximumConcurrentRequests`` fetches are in flight, and a title that cannot be resolved is
    /// simply absent from the answer: one dead alias must not empty the rail.
    ///
    /// - Parameters:
    ///   - aliases: Slugs of the releases, in display order.
    ///   - client: Client the requests go through.
    /// - Returns: The resolved releases by alias, and how many of them needed a request.
    nonisolated func resolve(_ aliases: [String], using client: AniLibertyClient) async -> Resolution {
        var resolved: [String: Release] = [:]
        var missing: [String] = []
        for alias in Self.unique(aliases) {
            if let release = await cachedRelease(for: alias) {
                resolved[alias] = release
            } else {
                missing.append(alias)
            }
        }
        guard !missing.isEmpty else {
            return Resolution(releases: resolved, fetchedCount: 0)
        }

        let fetched = await withTaskGroup(of: (String, Release?).self, returning: [String: Release].self) { group in
            var next = 0
            var results: [String: Release] = [:]
            // Fill the window first, then replace one finished request with one new one: never more than
            // `maximumConcurrentRequests` tasks alive.
            while next < min(Self.maximumConcurrentRequests, missing.count) {
                let alias = missing[next]
                group.addTask { [client] in await (alias, try? client.release(idOrAlias: alias)) }
                next += 1
            }
            while let finished = await group.next() {
                if let release = finished.1 {
                    results[finished.0] = release
                }
                if next < missing.count {
                    let alias = missing[next]
                    group.addTask { [client] in await (alias, try? client.release(idOrAlias: alias)) }
                    next += 1
                }
            }
            return results
        }

        for (alias, release) in fetched {
            await store(release, for: alias)
            resolved[alias] = release
        }
        return Resolution(releases: resolved, fetchedCount: missing.count)
    }

    /// Keeps the order and drops repeats, so a caller never pays twice for the same slug.
    private static func unique(_ aliases: [String]) -> [String] {
        var seen = Set<String>()
        return aliases.filter { seen.insert($0).inserted }
    }
}
