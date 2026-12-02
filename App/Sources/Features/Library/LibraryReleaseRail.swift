import AniLibertyKit
import Foundation
import Observation
import os

/// One account rail of «Медиатека»: «Избранное» or one of the five collections.
///
/// Both answer the same paged envelope (``CatalogPage``), so one model drives all six rails and the view only
/// supplies the title. Cards are fetched a page at a time while the viewer walks right, like «Самое
/// актуальное» on «Главная»: a page is requested when focus comes within ``pageAhead`` cards of the end, and
/// paging stops when the service reports no next page.
///
/// Signing in and out happens behind the profile cover, which does not unload the section, so
/// ``reloadAfterSessionChange()`` throws the previous account's answer away (see ``LibraryStore``).
@MainActor
@Observable
final class LibraryReleaseRail: Identifiable {
    /// What this rail asks the service for.
    enum Kind: Hashable {
        case favorites
        case collection(CollectionType)
    }

    enum State: Equatable {
        case idle
        case loading
        case loaded([Release])
        case empty
        case signedOut
        case failed(AniLibertyError)
    }

    /// Fetch the next page when focus is this close to the end of the loaded cards.
    static let pageAhead = 5

    let kind: Kind

    /// Releases per page. The favourites rail uses twenty, like «Самое актуальное»; a collection uses the
    /// client's own default of fifteen, which is what the collections endpoint is exercised with.
    @ObservationIgnored private let pageSize: Int

    private(set) var state: State = .idle
    /// When the rail was last brought up to date; feeds the hidden UI-test probe if one is ever added.
    private(set) var updatedAt: Date?
    /// Whether the service reported a page after the last one loaded.
    private(set) var hasMorePages = false
    /// `true` while a page is on the wire; never two pages at once.
    private(set) var isLoadingNextPage = false

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Library")

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private let tokenStore: AuthTokenStoring
    /// Traffic of the whole section, shared with the other rails.
    @ObservationIgnored private let metrics: LibraryMetrics
    /// Page the rail has loaded up to, one-based; zero until the first page arrives.
    @ObservationIgnored private var lastLoadedPage = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0

    init(
        kind: Kind,
        pageSize: Int = CatalogPage.defaultLimit,
        client: AniLibertyClient = AniLibertyClient(),
        tokenStore: AuthTokenStoring = AuthTokenStoreFactory.make(),
        metrics: LibraryMetrics = LibraryMetrics()
    ) {
        self.kind = kind
        self.pageSize = pageSize
        self.client = client
        self.tokenStore = tokenStore
        self.metrics = metrics
    }

    nonisolated var id: Kind {
        kind
    }

    /// Stable name of the rail for the log, language-neutral.
    private var railName: String {
        switch kind {
        case .favorites: "favorites"
        case let .collection(collection): collection.rawValue
        }
    }

    var releases: [Release] {
        if case let .loaded(releases) = state {
            return releases
        }
        return []
    }

    /// Whether the rail has cards to draw.
    var hasContent: Bool {
        !releases.isEmpty
    }

    /// Whether the model has no answer yet. `.signedOut`, `.empty` and `.failed` are settled answers.
    var isPending: Bool {
        switch state {
        case .idle, .loading: true
        case .loaded, .empty, .signedOut, .failed: false
        }
    }

    // MARK: Loading

    /// Loads the first page once; a loaded rail is repainted as it is instead of being fetched again.
    ///
    /// A signed-out answer is re-checked on the next visit, because the profile cover may have paired the TV
    /// without this model being recreated.
    func loadIfNeeded() {
        // Two appearances in a row (the section's root and its stack both report one) must not cancel and
        // restart a request that is already on the wire: that was a second full round of six.
        guard loadTask == nil else {
            return
        }
        switch state {
        case .idle, .signedOut, .failed:
            startLoad()
        case .loading, .loaded, .empty:
            return
        }
    }

    /// Re-reads the rail after the profile cover may have signed the TV in or out.
    func reloadAfterSessionChange() {
        state = .idle
        updatedAt = nil
        cancelPaging()
        startLoad()
    }

    private func startLoad() {
        loadGeneration += 1
        let generation = loadGeneration
        refreshTask?.cancel()
        refreshTask = nil
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else {
                return
            }
            await load()
            finishLoad(generation)
        }
    }

    /// Clears the bookkeeping of a finished load, and rescues a load that never produced a result.
    private func finishLoad(_ generation: Int) {
        guard loadGeneration == generation else {
            return
        }
        loadTask = nil
        if case .loading = state {
            state = .idle
        }
    }

    private func load() async {
        guard let token = await loadToken() else {
            return
        }
        state = .loading
        do {
            let page = try await fetchPage(1, token: token)
            guard !Task.isCancelled else {
                return
            }
            updatedAt = .now
            lastLoadedPage = page.currentPage
            hasMorePages = page.hasNextPage
            state = page.releases.isEmpty ? .empty : .loaded(page.releases)
            Self.logger.info(
                "Loaded \(page.releases.count, privacy: .public) cards for \(self.railName, privacy: .public)"
            )
        } catch {
            guard !Task.isCancelled else {
                return
            }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error(
                "Library rail \(self.railName, privacy: .public) failed: \(String(describing: mapped), privacy: .public)"
            )
            state = .failed(mapped)
        }
    }

    /// The stored session token, or `nil` after putting the rail into `.signedOut`.
    private func loadToken() async -> String? {
        let token: String?
        do {
            token = try await tokenStore.load()
        } catch {
            state = .signedOut
            return nil
        }
        guard let token else {
            state = .signedOut
            return nil
        }
        return token
    }

    // MARK: In-place refresh

    /// Re-reads page 1 right now, keeping the cards on screen until the answer is in.
    ///
    /// Called by the change signals (a title was added to a collection or a favourite was toggled) and by the
    /// section's refresh timer and its return from another tab. The list is replaced as a whole rather than
    /// merged: a library rail is a query, and a title removed from a collection must leave it, which a merge
    /// cannot express.
    ///
    /// - Returns: `true` when a refresh started; `false` when the rail has nothing to refresh, a load is
    ///   already on the wire, or the viewer has no account.
    @discardableResult
    func refreshNow() -> Bool {
        guard refreshTask == nil, loadTask == nil else {
            return false
        }
        switch state {
        case .loaded, .empty, .failed:
            break
        case .idle, .loading, .signedOut:
            return false
        }
        refreshTask = Task { [weak self] in
            await self?.refreshInPlace()
            self?.refreshTask = nil
        }
        return true
    }

    private func refreshInPlace() async {
        // A refresh never changes the account state: a transient keychain or session problem must not wipe a
        // rail that is on screen. Signing in and out goes through ``reloadAfterSessionChange()``.
        guard let token = try? await tokenStore.load() else {
            return
        }
        do {
            let page = try await fetchPage(1, token: token)
            guard !Task.isCancelled else {
                return
            }
            updatedAt = .now
            cancelPaging()
            lastLoadedPage = page.currentPage
            hasMorePages = page.hasNextPage
            state = page.releases.isEmpty ? .empty : .loaded(page.releases)
            Self.logger.info(
                "Refreshed \(page.releases.count, privacy: .public) cards for \(self.railName, privacy: .public)"
            )
        } catch {
            guard !Task.isCancelled else {
                return
            }
            // The viewer did not ask for this refresh: a hiccup keeps the rail that is already on screen.
            Self.logger.error(
                "Library refresh of \(self.railName, privacy: .public) failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
            )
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
        guard !isLoadingNextPage else {
            return
        }
        let page = lastLoadedPage + 1
        isLoadingNextPage = true
        pageTask = Task { [weak self] in
            await self?.appendPage(page)
        }
    }

    private func appendPage(_ pageNumber: Int) async {
        defer {
            isLoadingNextPage = false
            pageTask = nil
        }
        guard let token = try? await tokenStore.load() else {
            return
        }
        do {
            let page = try await fetchPage(pageNumber, token: token)
            guard !Task.isCancelled else {
                return
            }
            lastLoadedPage = max(lastLoadedPage, page.currentPage)
            hasMorePages = page.hasNextPage
            guard case let .loaded(current) = state else {
                return
            }

            // A release placed into the collection mid-walk can shift across a page boundary; a repeated id
            // would be a duplicated card and a second focus stop.
            var seen = Set(current.map(\.id))
            let additions = page.releases.filter { seen.insert($0.id).inserted }
            guard !additions.isEmpty else {
                return
            }
            state = .loaded(current + additions)
        } catch {
            guard !Task.isCancelled else {
                return
            }
            // The rail keeps what it has; the next focus near the end asks again.
            Self.logger
                .error("Library page failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
        }
    }

    private func cancelPaging() {
        pageTask?.cancel()
        pageTask = nil
        isLoadingNextPage = false
        hasMorePages = false
        lastLoadedPage = 0
    }

    private func fetchPage(_ page: Int, token: String) async throws -> CatalogPage {
        metrics.countRequests()
        Self.logger.info("\(self.railName, privacy: .public) page \(page, privacy: .public) requested")
        switch kind {
        case .favorites:
            return try await client.favorites(token: token, page: page, limit: pageSize)
        case let .collection(collection):
            return try await client.collectionReleases(collection, token: token, page: page, limit: pageSize)
        }
    }
}
