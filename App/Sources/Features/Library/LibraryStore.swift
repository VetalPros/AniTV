import AniLibertyKit
import Observation
import os

/// «Медиатека»'s rails, owned by the shell so coming back to the section paints what was already loaded
/// instead of loading it again (ADR 0028 §7).
///
/// `TabView` destroys the content of a section that is not selected, and the `@State` models inside it died
/// with it; the mechanism and the reason each model runs its own request are spelled out in ``HomeStore`` and
/// ``LatestReleasesViewModel``.
///
/// Three different events keep the section current, and they are deliberately different things:
///
/// * the first visit loads whatever is idle (``activate()``), with the skeleton;
/// * coming back to the section, and the app returning to the foreground, go through the section's
///   ``RefreshLoop``: a refresh only when the viewer has been away longer than
///   ``AutoRefreshPolicy/libraryStaleAfter``, so two appearances in a row cost one cycle, not two. A cycle
///   re-reads page 1 in place — the cards stay on screen while the answer is on its way;
/// * a change made *inside* the app arrives as a notification and is applied at once, whatever the clock says
///   (see ``LibraryChange``). That is the case the owner reported: adding a title to a collection and going
///   back used to need a relaunch, because nothing but the first appearance ever asked again.
@MainActor
@Observable
final class LibraryStore {
    /// The five collection rails in the owner's order: what is being watched first, the plans next, then the
    /// finished and the set-aside ones.
    static let collectionOrder: [CollectionType] = [.watching, .planned, .watched, .postponed, .abandoned]

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Library")

    /// «Продолжить просмотр»: the only rail a signed-out viewer gets, because the positions are local.
    let continueWatching: ContinueWatchingViewModel
    /// «Избранное», twenty cards a page.
    let favorites: LibraryReleaseRail
    /// One rail per collection, in ``collectionOrder``. An empty one draws nothing at all.
    let collections: [LibraryReleaseRail]
    /// Session cache of release episode ranges used by the rail caption panels, as on «Главная».
    let episodeRanges = EpisodeRangeStore()
    /// Requests and refreshes since launch; feeds the log and the hidden UI-test probe.
    let metrics: LibraryMetrics

    /// One loop for the whole section: every rail shares the same cadence and the same visibility, and a cycle
    /// is what the owner counts as "an update".
    @ObservationIgnored private lazy var refreshLoop = RefreshLoop(
        policy: AutoRefreshPolicy.make(kind: .library)
    ) { [weak self] in
        await self?.refreshRails()
    }

    init(
        client: AniLibertyClient = AniLibertyClient(),
        progressStore: PlaybackProgressStoring = PlaybackProgressStore(),
        tokenStore: AuthTokenStoring = AuthTokenStoreFactory.make()
    ) {
        let metrics = LibraryMetrics()
        self.metrics = metrics
        continueWatching = ContinueWatchingViewModel(
            client: client,
            progressStore: progressStore,
            cache: ReleaseAliasCache(),
            metrics: metrics
        )
        favorites = LibraryReleaseRail(
            kind: .favorites,
            pageSize: 20,
            client: client,
            tokenStore: tokenStore,
            metrics: metrics
        )
        collections = Self.collectionOrder.map { collection in
            LibraryReleaseRail(
                kind: .collection(collection),
                client: client,
                tokenStore: tokenStore,
                metrics: metrics
            )
        }
    }

    // MARK: Loading and refreshing

    /// Starts whatever has never loaded. All rails go out at once: a later rail must not wait for an earlier
    /// one's request to finish.
    ///
    /// A rail that already has an answer is left alone here; keeping it current is the refresh loop's job, so
    /// the section is not fetched again on every appearance.
    func activate() {
        continueWatching.loadIfNeeded()
        favorites.loadIfNeeded()
        for rail in collections {
            rail.loadIfNeeded()
        }
    }

    /// Tells the loop whether the section is on display and the app is in the foreground.
    ///
    /// Leaving stops the timer, and coming back after ``AutoRefreshPolicy/libraryStaleAfter`` refreshes once;
    /// a quick bounce between sections does not touch the service.
    func setVisible(_ visible: Bool) async {
        await refreshLoop.setVisible(visible)
    }

    /// One refresh cycle: every rail with an answer re-reads page 1, and the cards stay on screen meanwhile.
    ///
    /// Called by the loop (timer and return from away). A rail that is still loading its first page ignores
    /// this, so the first appearance cannot fetch anything twice.
    func refreshRails() async {
        var started = continueWatching.refreshNow()
        if favorites.refreshNow() {
            started = true
        }
        for rail in collections where rail.refreshNow() {
            started = true
        }
        finishCycle(started: started, reason: "timer")
    }

    // MARK: Change signals

    /// The viewer toggled a favourite somewhere in the app.
    func favoritesChanged() {
        finishCycle(started: favorites.refreshNow(), reason: "favorite")
    }

    /// The viewer moved a release between collections, or took it out of all of them.
    func collectionsChanged() {
        var started = false
        for rail in collections where rail.refreshNow() {
            started = true
        }
        finishCycle(started: started, reason: "collection")
    }

    /// The player wrote its final position for a session.
    func playbackProgressChanged() {
        finishCycle(started: continueWatching.refreshNow(), reason: "progress")
    }

    /// The account may have changed behind the profile cover, which does not unload «Медиатека». The account
    /// rails are asked again so a sign-in shows up and a sign-out does not leave the old titles on screen.
    func sessionMayHaveChanged() {
        favorites.reloadAfterSessionChange()
        for rail in collections {
            rail.reloadAfterSessionChange()
        }
    }

    /// Counts a real cycle and says in the log what it cost — the number a report or a UI test can quote.
    private func finishCycle(started: Bool, reason: String) {
        if started {
            metrics.countRefresh()
        }
        Self.logger.info(
            """
            Library refresh (\(reason, privacy: .public)) started=\(started, privacy: .public) \
            requests=\(self.metrics.requests, privacy: .public) \
            refreshes=\(self.metrics.refreshes, privacy: .public)
            """
        )
    }
}
