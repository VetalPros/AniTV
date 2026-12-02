import SwiftUI

/// Entry point of the tvOS application.
///
/// The app is deliberately thin: navigation lives in `RootShellView` — the system sidebar of ADR 0028 —
/// every screen is a function of its own `@Observable` view model, and all networking, decoding and
/// playback resolution happen inside `AniLibertyKit`.
@main
struct AniTVApp: App {
    /// UI-test fixtures are written before the first view exists, so «Медиатека» cannot read the progress
    /// store ahead of them. Only a launch argument reaches the seed (``LibraryProgressSeed``).
    init() {
        LibraryProgressSeed.applyIfAsked()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView()
        }
    }
}
