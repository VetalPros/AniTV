import AniLibertyKit
import Foundation
import Observation
import os

/// The «Обновления в избранном» rail: the viewer's favourites, newest change first.
///
/// The service reports no per-release "what changed" text, so recency is read from `fresh_at` — the field
/// the service moves when an episode lands (ADR 0031). Signed-out viewers get `.signedOut` and the rail is
/// not drawn at all: an empty favourite list and a missing account look the same to the viewer only if we
/// tell them apart ourselves.
///
/// The model is owned by ``HomeStore``, so it refreshes on its own cadence (``AutoRefreshPolicy/Kind``) while
/// the section is on display — a title favourited on the website shows up without relaunching. Its request
/// runs in a task it owns for the reason spelled out in ``LatestReleasesViewModel``.
@MainActor
@Observable
final class FavoritesUpdatesViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([Release])
        case empty
        case signedOut
        case failed(AniLibertyError)
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Favorites")

    /// How many cards the rail keeps. More than fits on screen, because a rail is meant to be walked.
    private static let railLimit = 20

    private(set) var state: State = .idle
    /// When the rail was last brought up to date; feeds the hidden UI-test probe.
    private(set) var updatedAt: Date?

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private let tokenStore: AuthTokenStoring
    @ObservationIgnored private let railLimit: Int
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private lazy var refreshLoop = RefreshLoop(
        policy: AutoRefreshPolicy.make(kind: .favorites)
    ) { [weak self] in
        await self?.refreshIfVisible()
    }

    init(
        client: AniLibertyClient = AniLibertyClient(),
        tokenStore: AuthTokenStoring = AuthTokenStoreFactory.make(),
        railLimit: Int = FavoritesUpdatesViewModel.railLimit
    ) {
        self.client = client
        self.tokenStore = tokenStore
        self.railLimit = railLimit
    }

    // MARK: Auto-refresh

    /// Tells the loop whether the rail is on display and the app is in the foreground.
    func setVisible(_ visible: Bool) async {
        await refreshLoop.setVisible(visible)
    }

    /// Stops the timer, e.g. when the scene goes to the background.
    func stopAutoRefresh() {
        refreshLoop.stop()
    }

    /// Reloads without disturbing what the viewer is looking at, and keeps the ids on screen in their order.
    private func refreshIfVisible() async {
        switch state {
        case let .loaded(current):
            await refreshInPlace(current: current)
        case .empty:
            await refreshInPlace(current: [])
        case .idle, .loading, .signedOut, .failed:
            return
        }
    }

    private func refreshInPlace(current: [Release]) async {
        guard let token = await loadToken() else { return }
        do {
            let page = try await client.favorites(token: token, page: 1, limit: railLimit)
            guard !Task.isCancelled else { return }
            updatedAt = .now
            let merged = RailContentMerge.merging(Self.newestFirst(page.releases), into: current)
            state = merged.isEmpty ? .empty : .loaded(Array(merged.prefix(railLimit)))
            Self.logger.info("Refreshed \(merged.count, privacy: .public) favourite updates")
        } catch {
            guard !Task.isCancelled else { return }
            // The viewer did not ask for this refresh: a hiccup keeps the rail that is already on screen.
            Self.logger
                .error(
                    "Favourites refresh failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
                )
        }
    }

    /// Loads the rail the first time, and re-checks the account after a signed-out answer: signing in
    /// happens in the profile cover, and a model that survives the section must not keep that answer
    /// forever. A failed first load is retried on the next visit, as a recreated section used to do.
    func loadIfNeeded() {
        switch state {
        case .idle, .signedOut, .failed:
            startLoad()
        case .loading, .loaded, .empty:
            return
        }
    }

    /// Re-reads the rail after the profile cover may have signed the TV in or out. The old answer is
    /// dropped first: a rail loaded for the previous account must not be merged into the new one's list.
    func reloadAfterSessionChange() {
        state = .idle
        updatedAt = nil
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
    /// A cancelled request must not leave the model on `.loading` for the rest of the app run; `.idle`
    /// lets the next visit try again. The generation check keeps a replaced load from clearing its
    /// successor's task.
    private func finishLoad(_ generation: Int) {
        guard loadGeneration == generation else { return }
        loadTask = nil
        if case .loading = state {
            state = .idle
        }
    }

    private func load() async {
        guard let token = await loadToken() else { return }
        state = .loading
        do {
            let page = try await client.favorites(token: token, page: 1, limit: railLimit)
            guard !Task.isCancelled else { return }
            let sorted = Self.newestFirst(page.releases)
            updatedAt = .now
            state = sorted.isEmpty ? .empty : .loaded(Array(sorted.prefix(railLimit)))
            Self.logger.info("Loaded \(sorted.count, privacy: .public) favourite updates")
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error("Favourites failed: \(String(describing: mapped), privacy: .public)")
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

    /// Newest change first: `fresh_at` moves when an episode lands, the other dates are a fallback.
    private static func newestFirst(_ releases: [Release]) -> [Release] {
        releases.sorted { lhs, rhs in
            (lhs.freshAt ?? lhs.updatedAt ?? .distantPast) > (rhs.freshAt ?? rhs.updatedAt ?? .distantPast)
        }
    }
}
