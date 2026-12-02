import AniLibertyKit
import Observation

/// «Медиатека»'s rails, owned by the shell so coming back to the section paints what was already loaded
/// instead of loading it again (ADR 0028 §7).
///
/// `TabView` destroys the content of a section that is not selected, and the `@State` models inside it died
/// with it; the mechanism and the reason each model runs its own request are spelled out in ``HomeStore`` and
/// ``LatestReleasesViewModel``. The history rail is re-read on every visit — playback is what changes it —
/// and the account rails keep their answer until the account changes.
@MainActor
@Observable
final class LibraryStore {
    /// The five collection rails in the owner's order: what is being watched first, the plans next, then the
    /// finished and the set-aside ones.
    static let collectionOrder: [CollectionType] = [.watching, .planned, .watched, .postponed, .abandoned]

    /// «Продолжить просмотр»: the only rail a signed-out viewer gets, because the positions are local.
    let continueWatching: ContinueWatchingViewModel
    /// «Избранное», twenty cards a page.
    let favorites: LibraryReleaseRail
    /// One rail per collection, in ``collectionOrder``. An empty one draws nothing at all.
    let collections: [LibraryReleaseRail]
    /// Session cache of release episode ranges used by the rail caption panels, as on «Главная».
    let episodeRanges = EpisodeRangeStore()

    init(
        client: AniLibertyClient = AniLibertyClient(),
        progressStore: PlaybackProgressStoring = PlaybackProgressStore(),
        tokenStore: AuthTokenStoring = AuthTokenStoreFactory.make()
    ) {
        continueWatching = ContinueWatchingViewModel(
            client: client,
            progressStore: progressStore,
            cache: ReleaseAliasCache()
        )
        favorites = LibraryReleaseRail(
            kind: .favorites,
            pageSize: 20,
            client: client,
            tokenStore: tokenStore
        )
        collections = Self.collectionOrder.map { collection in
            LibraryReleaseRail(kind: .collection(collection), client: client, tokenStore: tokenStore)
        }
    }

    /// Starts whatever has not loaded yet. All rails go out at once: a later rail must not wait for an
    /// earlier one's request to finish.
    func activate() {
        // The history is local and cheap to re-read, and a visit after playback is exactly when it changed.
        continueWatching.refresh()
        favorites.loadIfNeeded()
        for rail in collections {
            rail.loadIfNeeded()
        }
    }

    /// The account may have changed behind the profile cover, which does not unload «Медиатека». The account
    /// rails are asked again so a sign-in shows up and a sign-out does not leave the old titles on screen.
    func sessionMayHaveChanged() {
        favorites.reloadAfterSessionChange()
        for rail in collections {
            rail.reloadAfterSessionChange()
        }
    }
}
