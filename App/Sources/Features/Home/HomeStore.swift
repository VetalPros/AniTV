import Observation

/// «Главная»'s rails, owned by the shell so coming back to the section paints what was already loaded
/// instead of loading it again (ADR 0028 §7).
///
/// `TabView` destroys the content of a section that is not selected, and the `@State` models inside it
/// died with it: returning to «Главная» was a spinner over a fresh request. These models outlive that.
///
/// The first attempt at lifting them, on 2026-11-27, was reverted because the feed never left its loading
/// state. The mechanism was the section's `.task`: SwiftUI cancels it when the section is unloaded, the
/// view model's `load()` had already set `.loading`, and its cancellation guard returned without touching
/// the state again. With the model owned by the view that was invisible — the next section creation made a
/// new `.idle` model — but with the model owned by the shell the spinner stayed forever, because
/// `loadIfNeeded()` only ever started from `.idle`. Each model therefore runs its request in a task it owns
/// and drops a cancelled load back to `.idle`; see ``LatestReleasesViewModel``.
///
/// «Ожидается сегодня» joins as the third model, with its rail after the other two in ``HomeView``.
@MainActor
@Observable
final class HomeStore {
    let latest = LatestReleasesViewModel()
    let favorites = FavoritesUpdatesViewModel()
    let expected = ExpectedTodayViewModel()
    /// Session cache of release detail episode ranges used by the rail caption panels. Shared by every rail so
    /// a title seen in two of them costs one detail request (see ``EpisodeRangeStore``).
    let episodeRanges = EpisodeRangeStore()

    /// Starts whatever has not loaded yet. All three rails go out at once: a later rail must not wait for an
    /// earlier one's request to finish.
    func activate() {
        latest.loadIfNeeded()
        favorites.loadIfNeeded()
        expected.loadIfNeeded()
    }

    /// Screen visibility for every refresh loop. The section is the only place that knows whether the rails
    /// are on display and whether the app is in the foreground.
    func setVisible(_ visible: Bool) async {
        await latest.setVisible(visible)
        await favorites.setVisible(visible)
        await expected.setVisible(visible)
    }

    /// The account may have changed behind the profile cover, which does not unload «Главная». The
    /// favourites rail is asked again so a sign-in shows up and a sign-out does not leave the old
    /// account's titles on screen.
    func sessionMayHaveChanged() {
        favorites.reloadAfterSessionChange()
    }
}
