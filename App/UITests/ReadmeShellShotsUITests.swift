import XCTest

/// Captures the shell screens `README.md` shows besides the release card: the catalogue with its filter
/// picker, the profile pairing cover, «Медиатека» with its history and collection rails, and «Настройки»
/// with the progress-sync switch.
///
/// The tvOS home screen is not captured here: a UI-test run installs its own runner app, whose icon
/// lands next to AniTV as an empty placeholder. That frame is taken from the headless simulator instead,
/// after launching the app once and terminating it, so SpringBoard draws the real icon and Top Shelf.
///
/// Each screen launches with `-uiTestingSection`, so the capture does not depend on steering focus through
/// the sidebar first. One press Right collapses the panel, which is the state a viewer reads the screen in
/// and the one that keeps the account's name and avatar out of the published image. The library history is
/// written by the app itself under `-uiTestingSeedProgress`: fixed positions on releases that exist on the
/// service, so the bar and the caption are the same in every capture. The profile is captured signed out on
/// purpose: the pairing code is what the README describes.
final class ReadmeShellShotsUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 40

    @MainActor
    func testCaptureCatalogAndFilterPicker() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "catalog")
        app.launchForTesting()

        let chip = app.buttons["catalog.genreChip"]
        XCTAssertTrue(chip.waitForExistence(timeout: loadTimeout), "«Каталог» never showed its filter chips")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "latest.posterCard").firstMatch
                .waitForExistence(timeout: loadTimeout),
            "The catalogue grid stayed empty"
        )
        XCTAssertTrue(focusChip("catalog.genreChip", in: app), "The remote never reached the genre chip")
        Thread.sleep(forTimeInterval: 1)
        capture(app, named: "catalog")

        XCUIRemote.shared.press(.select)
        let picker = element("filterPicker.screen", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 15), "The genre chip did not open its picker")
        Thread.sleep(forTimeInterval: 1.5)
        capture(app, named: "catalog-filter")
        XCUIRemote.shared.press(.menu)
    }

    @MainActor
    func testCaptureProfilePairing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.signedOut]
            + UITestLaunchArguments.opening(section: "profile")
        app.launchForTesting()

        XCTAssertTrue(
            element("profile.pairingCode", in: app).waitForExistence(timeout: screenTimeout),
            "The profile cover never showed a pairing code"
        )
        Thread.sleep(forTimeInterval: 1.5)
        capture(app, named: "profile")
    }

    @MainActor
    func testCaptureLibraryAndSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.seedProgress, UITestLaunchArguments.homeProbe]
        app.launchForTesting()

        XCTAssertTrue(
            element("library.screen", in: app).waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up"
        )
        let historyCard = app.descendants(matching: .any)["library.continueCard"].firstMatch
        XCTAssertTrue(historyCard.waitForExistence(timeout: loadTimeout), "The history rail shows no cards")
        // One press Right collapses the panel and moves focus into the rail: the state a viewer reads the
        // screen in, and the one that keeps the account's name and avatar out of the published image.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertLessThan(historyCard.frame.minX, 400, "The sidebar never collapsed over «Медиатека»")
        capture(app, named: "library")

        // The account rails sit below the fold: Down walks the rails and scrolls the page until a collection
        // rail is on screen for the second frame.
        let watchingRail = element("library.rail.collection.watching", in: app)
        for _ in 0 ..< 6 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 1.2)
            if watchingRail.exists, watchingRail.frame.minY < 700 {
                break
            }
        }
        XCTAssertTrue(watchingRail.exists, "The account has no «Смотрю» rail to show")
        Thread.sleep(forTimeInterval: 1.2)
        capture(app, named: "library-collections")

        XCTAssertTrue(ShellNavigator.open(.settings, in: app), "«Настройки» never opened")
        let sync = app.descendants(matching: .any)["settings.progressSync"].firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: screenTimeout), "«Настройки» drew no sync switch")
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1)
        for _ in 0 ..< 6 where !sync.hasFocus {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(sync.hasFocus, "Down never reached the progress-sync switch")
        Thread.sleep(forTimeInterval: 1)
        capture(app, named: "settings")
    }

    // MARK: Helpers

    /// Down drops into the chip row; Left then walks it to the first chip.
    @MainActor
    private func focusChip(_ identifier: String, in app: XCUIApplication) -> Bool {
        let chip = app.buttons[identifier]
        guard chip.waitForExistence(timeout: loadTimeout) else { return false }
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.8)
        for _ in 0 ..< 6 {
            if chip.hasFocus {
                return true
            }
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        return chip.hasFocus
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Keeps the frame in the test report and writes the PNG the release process turns into a JPEG.
    @MainActor
    private func capture(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        write(screenshot, named: name)
    }

    @MainActor
    private func write(_ screenshot: XCUIScreenshot, named name: String) {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
