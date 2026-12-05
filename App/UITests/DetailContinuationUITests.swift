import XCTest

/// The detail screen's continuation rules, read from the hidden decision probe.
///
/// These are the numbers the owner sees as buttons: whether «Продолжить» exists, which episode it
/// resumes, and which episode «Смотреть» and the episode panel open. The app is launched on the
/// seeded «Блич» card and the watch state is supplied by `-uiTestingDetailProgress`, so the test does
/// not depend on the service or on the viewer's own history.
final class DetailContinuationUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 90
    private let progressFlag = "-uiTestingDetailProgress"
    private let probeFlag = "-uiTestingDetailProbe"

    /// A finished episode is history: «Смотреть» moves to the next one and «Продолжить» does not
    /// pretend a series with 0:00 is a continuation.
    @MainActor
    func testFinishedEpisodeMovesWatchForwardWithoutAResumeButton() {
        let app = launch(progress: "finished:3")
        let value = openDetailAndReadDecisions(in: app)

        XCTAssertTrue(value.contains("resume=none;"), "a finished episode produced a resume target: \(value)")
        XCTAssertTrue(value.contains("position=0;"), "the fake target carries a position: \(value)")
        XCTAssertTrue(value.contains("play=4;"), "«Смотреть» does not lead to episode 4: \(value)")
        XCTAssertTrue(value.contains("picker=4;"), "the panel does not start on episode 4: \(value)")
        XCTAssertFalse(
            resumeButton(in: app).waitForExistence(timeout: 3),
            "«Продолжить» is drawn for an unstarted episode"
        )
    }

    /// The last episode has nowhere to move to, so the screen keeps the old behaviour.
    @MainActor
    func testFinishedLastEpisodeKeepsWatchAtTheBeginning() {
        let app = launch(progress: "finished:last")
        let value = openDetailAndReadDecisions(in: app)
        let first = component("first", in: value)

        XCTAssertTrue(value.contains("resume=none;"), "the last finished episode produced a resume target: \(value)")
        XCTAssertTrue(
            value.contains("play=\(first);"),
            "«Смотреть» did not fall back to the first playable episode \(first): \(value)"
        )
        XCTAssertTrue(
            value.contains("picker=\(first);"),
            "the panel did not fall back to the first playable episode \(first): \(value)"
        )
        XCTAssertFalse(
            resumeButton(in: app).waitForExistence(timeout: 3),
            "«Продолжить» is drawn for a finished release"
        )
    }

    /// A real pause is what the viewer did last; it stays «Продолжить» even when an earlier episode
    /// was finished, while «Смотреть» still leads forward.
    @MainActor
    func testRealPauseSurvivesAnOlderFinishedEpisode() {
        let app = launch(progress: "paused:2:900:1420;finished:3")
        let value = openDetailAndReadDecisions(in: app)

        XCTAssertTrue(value.contains("resume=2;"), "the real pause is gone: \(value)")
        XCTAssertTrue(value.contains("position=900;"), "the pause lost its position: \(value)")
        XCTAssertTrue(value.contains("play=4;"), "«Смотреть» does not lead to episode 4: \(value)")
        XCTAssertTrue(value.contains("picker=4;"), "the panel does not start on episode 4: \(value)")
        XCTAssertTrue(resumeButton(in: app).waitForExistence(timeout: 10), "the real pause offers no «Продолжить»")
    }

    /// When the finished episode is newer than the pause, the viewer moved on: the pause is not a
    /// continuation and «Смотреть» leads to the episode after the finished one.
    @MainActor
    func testFinishedEpisodeNewerThanThePauseSuppressesIt() {
        let app = launch(progress: "paused:2:900:1420;finished:3:newer")
        let value = openDetailAndReadDecisions(in: app)

        XCTAssertTrue(value.contains("resume=none;"), "a pause behind the finished episode is resurrected: \(value)")
        XCTAssertTrue(value.contains("play=4;"), "«Смотреть» does not lead to episode 4: \(value)")
        XCTAssertTrue(value.contains("picker=4;"), "the panel does not start on episode 4: \(value)")
        XCTAssertFalse(
            resumeButton(in: app).waitForExistence(timeout: 3),
            "«Продолжить» is drawn for a pause the viewer left behind"
        )
    }

    // MARK: Steps

    /// Launches on «Медиатека» with the seeded history and the requested watch state.
    @MainActor
    private func launch(progress: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.signedOut,
                UITestLaunchArguments.seedProgress,
                progressFlag,
                progress,
                probeFlag,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["library.rail.continue"].firstMatch
                .waitForExistence(timeout: screenTimeout),
            "«Продолжить просмотр» never appeared"
        )
        return app
    }

    /// Opens the first history card (the seeded «Блич») and returns the settled probe value.
    @MainActor
    private func openDetailAndReadDecisions(in app: XCUIApplication) -> String {
        // The section row owns the default focus; one press right enters the rail.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        XCUIRemote.shared.press(.select)

        XCTAssertTrue(
            app.descendants(matching: .any)["detail.screen"].firstMatch.waitForExistence(timeout: screenTimeout),
            "the history card did not open its release"
        )
        let probe = app.descendants(matching: .any)["detail.decisionProbe"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: screenTimeout), "the detail screen exposes no decision probe")

        var value = ""
        let settled = UITestWait.until(screenTimeout) {
            value = (probe.value as? String) ?? ""
            return value.contains("resume=")
                && value.contains("play=") && !value.contains("play=-1")
                && value.contains("picker=") && !value.contains("picker=-1")
                && value.contains("first=") && !value.contains("first=-1")
        }
        XCTAssertTrue(settled, "the detail decisions never settled: \(value)")
        print("DETAIL \(value)")
        return value
    }

    /// The integer after `key=` in the probe value.
    private func component(_ key: String, in value: String) -> String {
        guard let range = value.range(of: "\(key)=") else {
            return "-1"
        }
        return String(value[range.upperBound...].prefix { $0.isNumber || $0 == "-" })
    }

    @MainActor
    private func resumeButton(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["detail.resumeButton"].firstMatch
    }
}
