import XCTest

/// «Продолжить просмотр» when the last episode was watched to the end.
///
/// The owner's request: a release watched to the end stays in the rail, with a full bar and «просмотрено» in its
/// caption, and the rail is ordered by the release's last touch rather than by whether something can be resumed.
/// The fixture is written by ``LibraryProgressSeed`` under `-uiTestingSeedProgress`: four records over four
/// releases, one of which is finished and has no pause at all.
final class LibraryWatchedRailUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let continueRailIdentifier = "library.rail.continue"
    private let continueCardIdentifier = "library.continueCard"

    /// A release watched to the end stays in «Продолжить просмотр»: its card carries a full bar and the caption
    /// panel says «Серия 5 · просмотрено» instead of a percentage. It also stands where it was last touched — the
    /// fixture is stamped between the paused «Блич» and «Хантер х Хантер», so the card right after the mixed
    /// release is the watched one. Before the rail read the store's «watching» list, a release whose newest
    /// record was finished left the rail entirely.
    @MainActor
    func testWatchedReleaseStaysInTheRailWithAWatchedCaption() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.signedOut,
                UITestLaunchArguments.seedProgress,
                UITestLaunchArguments.homeProbe,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[continueRailIdentifier]
                .firstMatch.waitForExistence(timeout: loadTimeout),
            "«Продолжить просмотр» never appeared"
        )
        let panel = app.descendants(matching: .any)["library.continue.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The history rail exposes no caption probe")
        XCTAssertTrue(
            UITestWait.until(10) { ((panel.value as? String) ?? "").contains("Блич") },
            "The mixed release is no longer the first card: \((panel.value as? String) ?? "no panel")"
        )

        // The rail opens on its first card, the mixed «Блич» at its pause. Walk right until the watched release
        // takes the panel, remembering the card it followed: that pair proves the watched release stands where it
        // was last touched, not at the end of the rail. The first Right may only hand the remote from the sidebar
        // to the rail, which is why the walk is a loop rather than one press.
        var lastText = (panel.value as? String) ?? ""
        var textBeforeWatched = lastText
        var watchedText: String?
        for _ in 0 ..< 4 where watchedText == nil {
            if lastText.contains("Ван-Пис") {
                watchedText = lastText
                break
            }
            textBeforeWatched = lastText
            XCUIRemote.shared.press(.right)
            _ = UITestWait.until(3) { ((panel.value as? String) ?? "") != lastText }
            lastText = (panel.value as? String) ?? ""
        }
        if watchedText == nil, lastText.contains("Ван-Пис") {
            watchedText = lastText
        }
        guard let watchedText else {
            return XCTFail("The watched release is not in the rail: \(lastText)")
        }
        XCTAssertTrue(
            textBeforeWatched.contains("Блич"),
            "The watched release does not follow the mixed release: \(textBeforeWatched) → \(watchedText)"
        )
        XCTAssertTrue(
            watchedText.contains("Серия 5"),
            "The watched release's caption lost its episode number: \(watchedText)"
        )
        XCTAssertTrue(
            watchedText.contains("просмотрено"),
            "The watched release's caption still prints a percentage instead of the state: \(watchedText)"
        )
        XCTAssertFalse(
            watchedText.contains("100 %"),
            "The watched release's caption prints a percentage next to «просмотрено»: \(watchedText)"
        )

        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", continueCardIdentifier))
            .firstMatch
        XCTAssertTrue(focused.waitForExistence(timeout: 5), "The watched card never took focus")
        XCTAssertEqual(
            focused.value as? String,
            "100%",
            "The watched release's bar is not full"
        )
        EpisodeMarkingShots.write(XCUIScreen.main.screenshot(), named: "library-card")
    }
}
