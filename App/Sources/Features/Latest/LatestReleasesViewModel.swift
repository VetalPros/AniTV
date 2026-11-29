import AniLibertyKit
import Foundation
import Observation
import os

/// Drives the endless «Самое актуальное» rail: one catalogue page of twenty at a time, background refreshes
/// while the section is on display, explicit reload on failure.
///
/// The rail used to read the latest-releases feed, a fixed handful of titles, so it always ended after a dozen
/// posters. The owner asked for the AndroidTV shape instead — keep walking right and older releases keep
/// arriving. That is the catalogue sorted by `FRESH_AT_DESC`, twenty per page (verified against the live
/// service: 1945 releases over 98 pages, pages do not overlap, page 1 starts where the feed starts). A page is
/// requested only when focus comes within ``pageAhead`` cards of the end of what is loaded, one page at a time,
/// and paging stops when the catalogue reports no next page.
///
/// The model is owned by ``HomeStore`` above the tabs (ADR 0028 §7), so its request cannot be run from the
/// section's `.task`: `TabView` cancels that when the section is unloaded, and the 2026-11-27 attempt showed what
/// a cancelled load does to a model that survives the view — it stayed on `.loading` and the rail never came
/// back. The request therefore runs in a task this type owns, and a cancelled one returns to `.idle` so the next
/// visit can try again.
@MainActor
@Observable
final class LatestReleasesViewModel {
    /// Every state the screen can be in. `empty` is distinct from `loaded([])` on purpose: the catalogue being
    /// empty is a message, not a grid with nothing in it.
    enum State {
        case idle
        case loading
        case loaded([Release])
        case empty
        case failed(AniLibertyError)
    }

    /// Releases per catalogue page. Twenty fills the screen more than twice over, so the first page alone reads
    /// as a rail; the client clamps the service's `1...50` limit anyway.
    static let pageSize = 20
    /// Fetch the next page when focus is this close to the end of the loaded cards.
    static let pageAhead = 5
    /// Catalogue order that matches the feed: a new episode lands at the top.
    private static let filter = CatalogFilter(sorting: "FRESH_AT_DESC")
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Latest")

    private(set) var state: State = .idle
    /// When the rail was last brought up to date; feeds the hidden UI-test probe.
    private(set) var updatedAt: Date?
    /// How many cards the rail currently holds; feeds the hidden UI-test probe and the paging rule.
    private(set) var loadedCount = 0
    /// Whether the catalogue reported a page after the last one loaded.
    private(set) var hasMorePages = false
    /// `true` while a page is on the wire; never two pages at once.
    private(set) var isLoadingNextPage = false

    @ObservationIgnored private let client: AniLibertyClient
    /// Page the rail has loaded up to, one-based; zero until the first page arrives.
    @ObservationIgnored private var lastLoadedPage = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private lazy var refreshLoop = RefreshLoop(
        policy: AutoRefreshPolicy.make(kind: .latest)
    ) { [weak self] in
        await self?.refreshIfVisible()
    }

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    // MARK: Auto-refresh

    /// Tells the loop whether the tab is on display and the app is in the foreground.
    func setVisible(_ visible: Bool) async {
        Self.logger.info("TEMP latest visible=\(visible, privacy: .public)")
        await refreshLoop.setVisible(visible)
    }

    /// Stops the timer, e.g. when the scene goes to the background.
    func stopAutoRefresh() {
        refreshLoop.stop()
    }

    /// Reloads without disturbing what the viewer is looking at.
    ///
    /// The loading state is only entered when there is nothing on screen yet; an already filled rail is
    /// updated in place. A refresh only replaces page 1: the pages already appended behind it stay exactly as
    /// they are, so a background tick neither shortens the endless rail nor throws the viewer's place away.
    private func refreshIfVisible() async {
        switch state {
        case .loaded, .empty:
            await refreshInPlace()
        case .idle, .loading, .failed:
            return
        }
    }

    private func refreshInPlace() async {
        do {
            // `refresh: true` bypasses the catalogue cache: this is the five-minute tick whose whole purpose is
            // to pick up a release that landed since the page was cached.
            let page = try await fetchPage(1, refresh: true)
            guard !Task.isCancelled else { return }
            // A page may have been appended while this request was on the wire; merging into the snapshot the
            // refresh started with would drop it. The live state is the one to refresh.
            let current: [Release]
            switch state {
            case let .loaded(latest):
                current = latest
            case .empty:
                current = []
            case .idle, .loading, .failed:
                return
            }
            updatedAt = .now
            lastLoadedPage = max(lastLoadedPage, page.currentPage)
            if current.isEmpty {
                hasMorePages = page.hasNextPage
                loadedCount = page.releases.count
                state = page.releases.isEmpty ? .empty : .loaded(page.releases)
            } else {
                let merged = Self.refreshing(page.releases, into: current)
                // Only a rail that has not paged yet can learn "there is no page 2" from the refresh; a rail
                // that already walked past page 1 keeps its own answer.
                if current.count == Self.pageSize {
                    hasMorePages = page.hasNextPage
                }
                loadedCount = merged.count
                state = merged.isEmpty ? .empty : .loaded(merged)
            }
            Self.logger.info("Refreshed latest releases, \(self.loadedCount, privacy: .public) on the rail")
        } catch {
            guard !Task.isCancelled else { return }
            // A background refresh never replaces a working rail with an error screen: the viewer did not ask
            // for anything, so the old list simply stays.
            Self.logger
                .error("Latest refresh failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
        }
    }

    /// Replaces the first page of `current` and keeps everything loaded behind it.
    ///
    /// ``RailContentMerge`` does its usual job on the ids that are already on screen: an unchanged set keeps
    /// the viewer's order and only the elements are replaced, so a refreshed episode count or rating lands
    /// without moving focus. A release the rail has never seen is prepended in the service's order; the rest of
    /// `current` follows in its own order, deduplicated by id. That is what keeps the tail: the cards of pages
    /// 2…N are never dropped by a refresh, even when page 1 itself changed.
    private static func refreshing(_ fresh: [Release], into current: [Release]) -> [Release] {
        let currentIDs = Set(current.map(\.id))
        let additions = fresh.filter { !currentIDs.contains($0.id) }
        let known = fresh.filter { currentIDs.contains($0.id) }
        let head = Array(current.prefix(min(fresh.count, current.count)))
        let mergedHead = RailContentMerge.merging(known, into: head)
        let mergedIDs = Set(mergedHead.map(\.id))

        var result = additions + mergedHead
        result += current.filter { !mergedIDs.contains($0.id) }
        var seen = Set<Int>()
        return result.filter { seen.insert($0.id).inserted }
    }

    // MARK: First load

    /// Loads the first page once per app run; a loaded rail is repainted as it is instead of being fetched
    /// again.
    func loadIfNeeded() {
        guard case .idle = state, loadTask == nil else { return }
        startLoad()
    }

    /// Cancels any in-flight request and starts a fresh one (the retry action). The loaded pages are dropped:
    /// this is the failure path, not a background tick.
    func reload() {
        cancelPaging()
        startLoad()
    }

    private func startLoad() {
        loadGeneration += 1
        let generation = loadGeneration
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            await load()
            finishLoad(generation)
        }
    }

    /// Clears the bookkeeping of a finished load, and rescues a load that never produced a result.
    ///
    /// A cancelled request must not leave the rail on the spinner: an `.idle` state lets the next visit start
    /// over. The generation check keeps a replaced load from clearing its successor's task.
    private func finishLoad(_ generation: Int) {
        guard loadGeneration == generation else { return }
        loadTask = nil
        if case .loading = state {
            state = .idle
        }
    }

    private func load() async {
        state = .loading
        do {
            let page = try await fetchPage(1)
            guard !Task.isCancelled else { return }
            updatedAt = .now
            lastLoadedPage = page.currentPage
            hasMorePages = page.hasNextPage
            loadedCount = page.releases.count
            state = page.releases.isEmpty ? .empty : .loaded(page.releases)
            Self.logger.info("Loaded \(page.releases.count, privacy: .public) latest releases")
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error("Latest releases failed: \(String(describing: mapped), privacy: .public)")
            state = .failed(mapped)
        }
    }

    // MARK: Endless paging

    /// Called when a card takes focus. Fetching starts only near the end of the loaded cards, and only one
    /// page is ever on the wire.
    ///
    /// - Parameter index: Position of the focused card among the loaded releases.
    func focusMoved(to index: Int) {
        guard case let .loaded(releases) = state, hasMorePages, !isLoadingNextPage,
              index >= releases.count - Self.pageAhead
        else {
            return
        }
        loadNextPage()
    }

    private func loadNextPage() {
        guard !isLoadingNextPage else { return }
        let page = lastLoadedPage + 1
        isLoadingNextPage = true
        pageTask = Task { [weak self] in
            await self?.appendPage(page)
        }
        Self.logger.info("Loading latest releases page \(page, privacy: .public)")
    }

    private func appendPage(_ pageNumber: Int) async {
        defer {
            isLoadingNextPage = false
            pageTask = nil
        }
        do {
            let page = try await fetchPage(pageNumber)
            guard !Task.isCancelled else { return }
            lastLoadedPage = max(lastLoadedPage, page.currentPage)
            hasMorePages = page.hasNextPage
            guard case let .loaded(current) = state else { return }

            // Pages do not overlap on the live service, but a release published mid-walk can shift one across
            // the boundary; a repeated id would be a duplicated card and a second focus stop.
            var seen = Set(current.map(\.id))
            let additions = page.releases.filter { seen.insert($0.id).inserted }
            guard !additions.isEmpty else { return }

            loadedCount = current.count + additions.count
            state = .loaded(current + additions)
            Self.logger.info("Appended \(additions.count, privacy: .public) latest releases")
        } catch {
            guard !Task.isCancelled else { return }
            // The rail keeps what it has; the next focus near the end asks again.
            Self.logger
                .error("Latest page failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
        }
    }

    private func cancelPaging() {
        pageTask?.cancel()
        pageTask = nil
        isLoadingNextPage = false
        hasMorePages = false
        lastLoadedPage = 0
        loadedCount = 0
    }

    private func fetchPage(_ page: Int, refresh: Bool = false) async throws -> CatalogPage {
        try await client.catalog(page: page, limit: Self.pageSize, filter: Self.filter, refresh: refresh)
    }
}
