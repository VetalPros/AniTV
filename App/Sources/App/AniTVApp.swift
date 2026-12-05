import SwiftUI

/// Entry point of the tvOS application.
///
/// The app is deliberately thin: navigation lives in `RootShellView` — the system sidebar of ADR 0028 —
/// every screen is a function of its own `@Observable` view model, and all networking, decoding and
/// playback resolution happen inside `AniLibertyKit`.
@main
struct AniTVApp: App {
    /// The UI-test fixtures are swept — and written again only under a launch argument — before the first view
    /// exists, so «Медиатека» reads one state or the other and never a half-applied one
    /// (``LibraryProgressSeed``). A production launch only sweeps, so the fixtures cannot outlive the app.
    init() {
        LibraryProgressSeed.prepare()
        // The release screen's records move aside for the episode-marking test: a mark written by a test must not
        // outlive it, and the test needs the release screen's episodes to start unmarked
        // (``ReleaseProgressEnvironment``).
        ReleaseProgressEnvironment.prepare()
        // The same switch that makes the gesture test meaningful is restored here rather than in the shell's
        // asynchronous reset: the release screen reads it when it appears, which can happen before the shell is
        // done talking to the account.
        EpisodeMarkingSettingsStore.restoreDefaultsIfAsked()
        // Diagnostic only: `-uiTestingProgressSyncSpike` proves the account progress endpoints. The player
        // itself is fed by `ProgressSyncService`; without the argument this does nothing.
        ProgressSyncSpike.startIfRequested()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView()
        }
    }
}
