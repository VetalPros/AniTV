import AniLibertyKit
import Foundation
import Observation
import os

/// «Продолжить просмотр»: the releases the viewer is in the middle of, newest first, one card per release.
///
/// This is the only rail of «Медиатека» that works without an account, because the positions live on the
/// device (``PlaybackProgressStore``), not on the service. The store keeps a record by alias only, so the rail
/// resolves the releases themselves through ``ReleaseAliasCache`` — at most four requests at once, cached for
/// the next visit.
///
/// The model is owned by ``LibraryStore`` above the tabs (ADR 0028 §7), so a section switch repaints the last
/// answer instead of starting over. Its request therefore runs in a task it owns, and a cancelled one returns
/// to `.idle`, exactly like the «Главная» rails (see ``LatestReleasesViewModel``).
@MainActor
@Observable
final class ContinueWatchingViewModel {
    /// One card: the release and what the rail knows about its episode.
    struct Entry: Identifiable, Equatable {
        let release: Release
        /// Watched progress, `nil` when the episode's length was never stored: no bar and no panel line then.
        let meta: ContinueWatchingMeta?

        var id: Int {
            release.id
        }
    }

    enum State: Equatable {
        case idle
        case loading
        case loaded([Entry])
        case empty
        /// The positions exist, but not one of their releases could be loaded. Retrying is the only way out.
        case failed
    }

    /// How many releases the rail asks the store for: one screenful of a rail, walked left to right.
    static let limit = 20

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Library")

    private(set) var state: State = .idle
    /// When the rail was last brought up to date; feeds the hidden UI-test probe if one is ever added.
    private(set) var updatedAt: Date?

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private let progressStore: PlaybackProgressStoring
    @ObservationIgnored private let cache: ReleaseAliasCache
    /// Traffic of the whole section, shared with the other rails.
    @ObservationIgnored private let metrics: LibraryMetrics
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(
        client: AniLibertyClient = AniLibertyClient(),
        progressStore: PlaybackProgressStoring = PlaybackProgressStore(),
        cache: ReleaseAliasCache = ReleaseAliasCache(),
        metrics: LibraryMetrics = LibraryMetrics()
    ) {
        self.client = client
        self.progressStore = progressStore
        self.cache = cache
        self.metrics = metrics
    }

    var entries: [Entry] {
        if case let .loaded(entries) = state {
            return entries
        }
        return []
    }

    /// Whether the rail has cards to draw.
    var hasContent: Bool {
        !entries.isEmpty
    }

    /// Whether the model has no answer yet; a `.failed` model is settled, it just has nothing to draw.
    var isPending: Bool {
        switch state {
        case .idle, .loading: true
        case .loaded, .empty, .failed: false
        }
    }

    /// Loads the rail the first time. A later visit is handled by ``refresh()``.
    func loadIfNeeded() {
        guard isPending, task == nil else {
            return
        }
        start(showSpinner: true)
    }

    /// Re-reads the store right now and keeps the current cards until the answer is in.
    ///
    /// Called by the change signals (the player wrote its final position) and by the section's refresh timer.
    /// The store read is local, and the alias cache usually answers without a request, so this is cheap enough
    /// to run on every visit.
    ///
    /// - Returns: `true` when a refresh started; `false` when a load already owns the model.
    @discardableResult
    func refreshNow() -> Bool {
        guard task == nil, !isPending else {
            return false
        }
        start(showSpinner: false)
        return true
    }

    /// Drops the current answer and starts over; the retry action of the failed rail.
    func reload() {
        start(showSpinner: true)
    }

    private func start(showSpinner: Bool) {
        generation += 1
        let current = generation
        task?.cancel()
        if showSpinner {
            state = .loading
        }
        task = Task { [weak self] in
            guard let self else {
                return
            }
            await load()
            finish(current)
        }
    }

    /// Clears the bookkeeping of a finished load, and rescues a load that never produced a result.
    ///
    /// The generation check keeps a replaced load from clearing its successor's task.
    private func finish(_ current: Int) {
        guard generation == current else {
            return
        }
        task = nil
        if case .loading = state {
            state = .idle
        }
    }

    private func load() async {
        let records = await progressStore.recentWatchingProgress(limit: Self.limit)
        guard !Task.isCancelled else {
            return
        }
        guard !records.isEmpty else {
            updatedAt = .now
            state = .empty
            return
        }

        let releases = await cache.resolve(records.map(\.releaseAlias), using: client)
        metrics.countRequests(releases.fetchedCount)
        guard !Task.isCancelled else {
            return
        }

        let entries = records.compactMap { record -> Entry? in
            guard let release = releases.releases[record.releaseAlias] else {
                return nil
            }
            return Entry(release: release, meta: Self.meta(of: record, in: release))
        }
        updatedAt = .now
        // A position whose release cannot be loaded leaves nothing to draw; saying "your library is empty"
        // over a store that is not would hide the failure, so the rail asks for a retry instead.
        state = entries.isEmpty ? .failed : .loaded(entries)
        Self.logger.info(
            "Loaded \(entries.count, privacy: .public) continue-watching cards from \(records.count, privacy: .public) records, \(releases.fetchedCount, privacy: .public) fetched"
        )
    }

    /// Progress of the record as the whole percent the card and the panel both print.
    ///
    /// The fraction is clamped once and rounded once, here: everything downstream — the bar's width, the number
    /// in the caption panel and the card's accessibility value — is this same integer.
    ///
    /// A release watched to the end stays in the rail (``PlaybackProgressStoring/recentWatchingProgress(limit:)``)
    /// and arrives here as its finished record: the bar is full, and the caption panel names the state instead of
    /// printing a number. A finished episode whose length the service never published gets the same full bar,
    /// because the mark itself is what the card is showing.
    ///
    /// The episode number is kept only while `release` still publishes it (``Release/publishedOrdinal(_:)``):
    /// the release is the authority on how many episodes exist, never the stored record.
    ///
    /// - Parameters:
    ///   - record: Stored position of one episode.
    ///   - release: Release the position belongs to, as the service returns it today.
    /// - Returns: The progress, or `nil` when the episode has neither a length nor a watched mark.
    private static func meta(of record: PlaybackProgress, in release: Release) -> ContinueWatchingMeta? {
        let ordinal = release.publishedOrdinal(record.episodeOrdinal)
        if record.isFinished {
            return ContinueWatchingMeta(percent: 100, episodeOrdinal: ordinal, isFinished: true)
        }
        guard let duration = record.duration, duration > 0 else {
            return nil
        }
        let fraction = min(max(record.position / duration, 0), 1)
        return ContinueWatchingMeta(
            percent: Int((fraction * 100).rounded()),
            episodeOrdinal: ordinal,
            isFinished: false
        )
    }
}
