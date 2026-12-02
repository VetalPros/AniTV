import XCTest

/// Proof that «Медиатека» keeps itself current by itself, and that it does so politely.
///
/// Two counters are the whole measurement: how many requests the section has issued and how many refresh cycles
/// actually did something. They live in the app's hidden probe (`LibraryProbe`), because a request count is not
/// something a viewer may see and not something a screenshot can show.
///
/// * Appearing twice in a row must not cost a refetch: the section's refresh only runs when the viewer was away
///   longer than the staleness window, which is the rule `AutoRefreshPolicy` exists for.
/// * Coming back after a real absence must refetch — and must do it in place: the rail stays on screen and no
///   skeleton appears over it.
final class LibraryRefreshUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60

    private let railIdentifier = "library.rail.continue"
    private let loadingIdentifier = "library.loading"
    private let requestsIdentifier = "library.requests"
    private let refreshesIdentifier = "library.refreshes"

    /// Two appearances inside the staleness window: the second must not ask the service anything.
    ///
    /// The window is set to an hour so the rule can never fire during the test; the refresh timer keeps its
    /// production cadence (three minutes) so it cannot mask the result either. What is measured is appearance
    /// handling, not the clock.
    @MainActor
    func testRepeatedAppearancesDoNotRefetchTheLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library") + [
            UITestLaunchArguments.seedProgress,
            UITestLaunchArguments.libraryProbe,
            UITestLaunchArguments.staleAfter, "3600",
        ]
        app.launchForTesting()

        XCTAssertTrue(
            element(railIdentifier, in: app).waitForExistence(timeout: loadTimeout),
            "«Медиатека» never showed its history rail"
        )
        let before = settledCounters(in: app)
        XCTAssertGreaterThan(before.requests, 0, "The section reported no requests at all; the probe is not wired")

        for _ in 0 ..< 2 {
            XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» never opened")
            XCTAssertTrue(ShellNavigator.open(.library, in: app), "«Медиатека» never came back")
        }

        let after = settledCounters(in: app)
        print("Library counters — before: \(before), after two appearances: \(after)")
        XCTAssertLessThanOrEqual(
            after.refreshes - before.refreshes,
            1,
            "Two appearances in a row refreshed the rails more than once"
        )
        XCTAssertEqual(
            after.requests,
            before.requests,
            "Coming back to the section inside the staleness window asked the service again"
        )
        attach(app, named: "library-refresh-no-storm")
    }

    /// Coming back after being away longer than the staleness window refreshes once, in place: the cards stay
    /// on screen and the skeleton never comes back.
    @MainActor
    func testReturningAfterAWhileRefreshesTheLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library") + [
            UITestLaunchArguments.seedProgress,
            UITestLaunchArguments.libraryProbe,
            UITestLaunchArguments.staleAfter, "1",
        ]
        app.launchForTesting()

        XCTAssertTrue(
            element(railIdentifier, in: app).waitForExistence(timeout: loadTimeout),
            "«Медиатека» never showed its history rail"
        )
        let before = settledCounters(in: app)

        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» never opened")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(ShellNavigator.open(.library, in: app), "«Медиатека» never came back")

        let refreshed = UITestWait.until(25) {
            let refreshes = readInt(refreshesIdentifier, in: app)
            let requests = readInt(requestsIdentifier, in: app)
            return refreshes > before.refreshes && requests > before.requests
        }
        let after = settledCounters(in: app)
        print("Library counters — before: \(before), after a real return: \(after)")
        XCTAssertTrue(refreshed, "Coming back after a real absence did not refresh the rails")
        XCTAssertTrue(
            element(railIdentifier, in: app).exists,
            "The rail disappeared during the in-place refresh"
        )
        XCTAssertFalse(
            element(loadingIdentifier, in: app).exists,
            "The refresh put a skeleton over rails that were already showing"
        )
        attach(app, named: "library-refresh-after-return")
    }

    // MARK: Probe

    /// The counter value of a probe element, or `-1` while the element does not exist (the section is not on
    /// screen, or the probe launch argument is missing).
    @MainActor
    private func readInt(_ identifier: String, in app: XCUIApplication) -> Int {
        guard let value = element(identifier, in: app).value as? String, let number = Int(value) else {
            return -1
        }
        return number
    }

    /// Both counters after they stopped moving: three equal samples in a row, so a slow first load cannot be
    /// mistaken for a refresh that happened later.
    @MainActor
    private func settledCounters(in app: XCUIApplication) -> (requests: Int, refreshes: Int) {
        var last = (-2, -2)
        var stable = 0
        for _ in 0 ..< 30 {
            let current = (
                readInt(requestsIdentifier, in: app),
                readInt(refreshesIdentifier, in: app)
            )
            if current == last {
                stable += 1
                if stable >= 2 {
                    return current
                }
            } else {
                stable = 0
                last = current
            }
            Thread.sleep(forTimeInterval: 0.6)
        }
        return last
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attach(_: XCUIApplication, named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
