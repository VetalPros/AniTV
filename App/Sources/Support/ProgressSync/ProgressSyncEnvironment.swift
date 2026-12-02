import AniLibertyKit
import Foundation

/// Chooses the collaborators of the progress-sync layer for this process, and keeps a UI-test run away
/// from the live account.
///
/// The queue, the history read and the setting all look like production here; only a UI-test process swaps
/// in doubles. That matters twice: a test must not write progress into the account it is signed in to, and
/// the account's own history must not leak into the local store between two tests («Продолжить просмотр»
/// would then show titles the test never seeded). A normal launch — simulator, television, TestFlight — has
/// none of the markers below, so it gets the real client, the Keychain token and the standard domain.
enum ProgressSyncEnvironment {
    /// Launch argument that starts the app with syncing off, whatever the stored switch says.
    static let disabledArgument = "-uiTestingProgressSyncOff"

    /// Domain for the switch in a UI-test process: never the viewer's real preference.
    private static let settingsSuite = "tv.anitv.uitests.progressSync.settings"

    /// Domain for unsent records in a UI-test process.
    private static let pendingSuite = "tv.anitv.uitests.progressSync.pending"

    /// Whether this process should keep the sync layer away from the live account.
    ///
    /// The marker is the project's own `-uiTesting…` launch argument. XCUITest drives the app from another
    /// process and injects no XCTest configuration into it, and the simulator hands every later launch a
    /// stale `TESTMANAGERD_*` socket once a test session has run, so neither is evidence of a test. Every UI
    /// test therefore launches through `XCUIApplication.launchForTesting()`, which adds a marker of its own;
    /// a normal launch carries none of them.
    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-uiTesting") }
    }

    /// Domain the switch is stored in.
    static var settingsDefaults: UserDefaults {
        suite(named: settingsSuite)
    }

    /// Persistence of records the queue still has to deliver.
    static var storage: ProgressSyncStorage {
        ProgressSyncStorage(defaults: suite(named: pendingSuite))
    }

    /// Session store the queue and the history read use.
    static var tokens: any AuthTokenStoring {
        isUITesting ? UITestSyncTokenStore() : AuthTokenStoreFactory.make()
    }

    /// The progress calls.
    static var server: any ProgressSyncServer {
        isUITesting ? UITestProgressSyncServer() : AniLibertyClient()
    }

    /// Whether the app may read the account's history in this process.
    static var readsHistory: Bool {
        !isUITesting
    }

    private static func suite(named name: String) -> UserDefaults {
        // The names above are constants, so the failable initialiser cannot say no in practice; falling
        // back to the standard domain keeps the app working even if it does, instead of crashing.
        UserDefaults(suiteName: name) ?? .standard
    }
}

/// Session store with a constant token, used only by a UI-test process.
///
/// It exists so the offline server is reached and the queue drains to `.idle`: with no token at all the
/// queue would report «нужен вход» on the settings screen of every test, which is not what the screen is
/// being checked for. Nothing is ever sent, because the server below never leaves the device.
struct UITestSyncTokenStore: AuthTokenStoring {
    func load() async throws -> String? {
        "ui-testing-progress-sync"
    }

    func save(_: String) async throws {}

    func delete() async throws {}
}

/// Server double that accepts every write without a network, used only by a UI-test process.
///
/// The history call is never made: ``ProgressSyncEnvironment/readsHistory`` is `false` under test.
struct UITestProgressSyncServer: ProgressSyncServer {
    func updateWatchTimecodes(_: [WatchTimecodeUpdate], token _: String?) async throws -> ProgressMutation {
        ProgressMutation(status: 200, payload: Data())
    }

    func watchHistory(
        token _: String?,
        period _: WatchHistoryPeriod?,
        status _: WatchHistoryStatus?,
        page _: Int,
        limit _: Int
    ) async throws -> ProgressAnswer<WatchHistoryPage> {
        throw ProgressSyncError.notSignedIn
    }
}
