import AniLibertyKit
import Foundation
import os

/// Session cache of the episode ranges the «Главная» caption panels show.
///
/// The catalogue and the feed return no episodes at all, and `episodes_total` is the **announced** count rather
/// than what is published, so the only honest source of «Серии: 1-9» is the release detail endpoint. A rail can
/// hold hundreds of cards, so the request budget is strict: **one detail request per release per app run**.
///
/// The store is asked in two ways:
///
/// - a rail **prefetches** the cards in and just around the visible window while the viewer walks it, so a focus
///   normally finds the answer already cached (``prefetch(releases:tag:around:ahead:)``);
/// - the caption panel asks for the focused card (`range(for:)`), which waits for a prefetch already on the
///   wire instead of starting a second one.
///
/// Prefetches are bounded: at most ``maxConcurrentPrefetches`` requests are on the wire, the rest wait in a
/// queue, and a window that moved on no longer needs its old cards — those requests are cancelled. Concurrent
/// asks for one release share one task, and every answer is remembered for the session.
actor EpisodeRangeStore {
    /// What the panel can learn without waiting.
    enum CachedRange {
        /// The release has been asked before; `range` is `nil` when it publishes no episodes.
        case loaded(ClosedRange<Int>?)
        /// A request for the release is on the wire; waiting for it costs no dwell.
        case inFlight
        /// Nothing is known yet: the panel applies its dwell before spending a request.
        case missing
    }

    private enum Outcome {
        case range(ClosedRange<Int>?)
        case cancelled
    }

    /// Requests allowed on the wire at once while prefetching. Enough to keep a walking viewer ahead, few
    /// enough that opening a screen is not a burst.
    private static let maxConcurrentPrefetches = 3
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "EpisodeRangeStore")

    private let client: AniLibertyClient
    private var cache: [Int: CacheEntry] = [:]
    private var inFlight: [Int: Task<Outcome, Never>] = [:]
    /// Ids each rail currently wants, keyed by the rail's identifier.
    private var wantedByTag: [String: Set<Int>] = [:]
    /// Prefetches waiting for a free slot.
    private var queue: [Int] = []
    /// Prefetches currently on the wire.
    private var prefetching: Set<Int> = []
    /// Releases a panel is waiting for right now. A window that moves must not cancel them.
    private var pinned: Set<Int> = []

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    /// What is known about `release` right now, without starting a request.
    func cachedRange(for release: Release) -> CachedRange {
        if let entry = cache[release.id] {
            return .loaded(entry.range)
        }
        if inFlight[release.id] != nil {
            return .inFlight
        }
        return .missing
    }

    /// Episode range of `release`, fetching its detail at most once per app run.
    ///
    /// - Parameter release: Card the panel is describing; only its identifier is used for the request.
    /// - Returns: The lowest and highest published `ordinal`, or `nil` when the release has none or the detail
    ///   could not be read.
    func range(for release: Release) async -> ClosedRange<Int>? {
        let id = release.id
        pinned.insert(id)
        defer { pinned.remove(id) }

        while true {
            if let entry = cache[id] {
                return entry.range
            }
            if let task = inFlight[id] {
                switch await task.value {
                case let .range(range):
                    return range
                case .cancelled:
                    // The prefetch window moved while the panel waited; ask again rather than reporting a
                    // release as having no episodes because its request was cancelled.
                    continue
                }
            }
            queue.removeAll { $0 == id }
            let task = startTask(id: id, identifier: String(id), prefetch: false)
            switch await task.value {
            case let .range(range):
                return range
            case .cancelled:
                continue
            }
        }
    }

    /// Asks for the details of the cards around `index`, and drops the cards the rail no longer needs.
    ///
    /// A rail calls this when it appears (first card, so the panel's fallback card is complete) and whenever
    /// focus moves (the cards just behind and ahead of the visible window). Requests are deduplicated by id,
    /// shared with the panel's own asks and bounded by ``maxConcurrentPrefetches``.
    ///
    /// - Parameters:
    ///   - releases: The rail's list, in display order.
    ///   - tag: Identity of the rail, so two rails' windows do not cancel each other.
    ///   - index: The card holding focus (or the first card before the rail is focused).
    ///   - ahead: How many cards after `index` to warm; one card behind is always included for Back presses.
    func prefetch(releases: [Release], tag: String, around index: Int, ahead: Int) {
        guard !releases.isEmpty else {
            wantedByTag[tag] = []
            prune()
            return
        }
        let lower = max(0, index - 1)
        let upper = min(releases.count, max(lower, index + ahead))
        let ids = Set(releases[lower ..< upper].map(\.id))
        wantedByTag[tag] = ids
        prune()

        for id in ids where cache[id] == nil && inFlight[id] == nil && !queue.contains(id) {
            queue.append(id)
        }
        pump()
    }

    /// Forgets what a rail wanted; its queued prefetches are dropped and the ones on the wire are cancelled.
    func cancelPrefetch(tag: String) {
        wantedByTag[tag] = nil
        prune()
    }

    // MARK: Scheduling

    private func startTask(id: Int, identifier: String, prefetch: Bool) -> Task<Outcome, Never> {
        if prefetch {
            prefetching.insert(id)
        }
        let client = client
        let task = Task<Outcome, Never> { [weak self] in
            let started = Date.now
            Self.logger.debug("detail start id=\(identifier, privacy: .public)")
            let outcome: Outcome
            do {
                let detail = try await client.release(idOrAlias: identifier)
                let ordinals = detail.episodes.map(\.ordinal)
                Self.logger.debug(
                    "detail done id=\(identifier, privacy: .public) ms=\(Int(Date.now.timeIntervalSince(started) * 1000)) episodes=\(ordinals.count)"
                )
                if let first = ordinals.min(), let last = ordinals.max() {
                    outcome = .range(first ... last)
                } else {
                    outcome = .range(nil)
                }
            } catch is CancellationError {
                Self.logger.debug("detail cancelled id=\(identifier, privacy: .public)")
                outcome = .cancelled
            } catch {
                Self.logger.debug(
                    "detail failed id=\(identifier, privacy: .public) ms=\(Int(Date.now.timeIntervalSince(started) * 1000))"
                )
                outcome = .range(nil)
            }
            await self?.finish(id: id, outcome: outcome)
            return outcome
        }
        inFlight[id] = task
        return task
    }

    private func finish(id: Int, outcome: Outcome) {
        inFlight[id] = nil
        let wasPrefetch = prefetching.remove(id) != nil
        switch outcome {
        case let .range(range):
            cache[id] = CacheEntry(range: range)
        case .cancelled:
            // Nothing is remembered: a cancelled prefetch is not an answer. If the window came back to this
            // card while the cancellation was finishing, put it back in the queue.
            if isWanted(id), cache[id] == nil, inFlight[id] == nil {
                queue.append(id)
            }
        }
        if wasPrefetch {
            pump()
        }
    }

    /// Drops queued prefetches the rails no longer want and cancels those already on the wire.
    private func prune() {
        let wanted = wantedByTag.values.reduce(into: Set<Int>()) { $0.formUnion($1) }
        queue.removeAll { !wanted.contains($0) }
        for id in prefetching where !wanted.contains(id) && !pinned.contains(id) {
            inFlight[id]?.cancel()
        }
    }

    /// Starts queued prefetches until the concurrency budget is spent.
    private func pump() {
        while prefetching.count < Self.maxConcurrentPrefetches, !queue.isEmpty {
            let id = queue.removeFirst()
            guard cache[id] == nil, inFlight[id] == nil, isWanted(id) else { continue }
            _ = startTask(id: id, identifier: String(id), prefetch: true)
        }
    }

    private func isWanted(_ id: Int) -> Bool {
        wantedByTag.values.contains { $0.contains(id) }
    }

    private struct CacheEntry {
        let range: ClosedRange<Int>?
    }
}
