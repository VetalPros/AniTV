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
        // Diagnostic only: `-uiTestingProgressSyncSpike` proves the account progress endpoints before the
        // player is allowed to use them. Without the argument it does nothing, so the player keeps writing
        // progress locally (see `ProgressSyncSpike`).
        ProgressSyncSpike.startIfRequested()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView()
        }
    }
}
