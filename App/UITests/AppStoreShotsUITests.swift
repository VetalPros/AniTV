import XCTest

/// Captures the App Store screenshots of tvOS (1920×1080) in one pass, so the set can be refreshed by
/// running one command instead of cropping images by hand. The images are the deliverable; the assertions
/// only make sure each screen is really on display before it is captured.
///
/// Eight frames, in the order a viewer meets the app: the home rails, search, the catalogue, a release page,
/// the blocks that close it, its episode panel, «Медиатека» and «Настройки». Every frame is taken with the
/// sidebar collapsed: its header draws the account's name and avatar, and this repository is public.
///
/// `scripts/capture-appstore-screenshots.sh` runs this test and copies the attachments into
/// `docs/appstore/screenshots/`.
final class AppStoreShotsUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settle: TimeInterval = 1.5

    @MainActor
    func testCaptureStoreScreenshots() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Shipped defaults and the deterministic «Продолжить просмотр» fixtures: the poster scale, the
        // switches and the history rail are then the same in every capture. The fixtures live in the
        // device's own store, are removed by the next launch, and never reach the account — the launch is
        // marked as a test, which keeps the sync layer offline.
        app.launchArguments = [UITestLaunchArguments.resetSettings, UITestLaunchArguments.seedProgress]
        app.launchForTesting()

        captureHome(in: app)
        captureSection(.search, named: "02-search", in: app)
        captureSection(.catalog, named: "03-catalog", in: app)
        captureRelease(in: app)
        captureReleaseSections(in: app)
        captureEpisodePanel(in: app)
        captureSettings(in: app)
        captureLibrary(in: app)
    }

    // MARK: Shell frames

    /// «Главная» with the sidebar collapsed. The app opens with focus in the panel, whose header names the
    /// account; one press Right moves focus into the rails and collapses it.
    @MainActor
    private func captureHome(in app: XCUIApplication) {
        XCTAssertTrue(
            element("home.rail.latest", in: app).waitForExistence(timeout: loadTimeout),
            "«Главная» never showed its rails"
        )
        // The second rail belongs to the account: wait for it so the frame shows both, but a TV without a
        // session simply has none and the first rail is still a valid «Главная».
        _ = element("home.rail.favorites", in: app).waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: settle)
        collapseSidebar(in: app)
        attach(app, named: "01-home")
    }

    /// One of the two catalogue modes, reached through the sidebar like a viewer reaches it.
    @MainActor
    private func captureSection(_ section: ShellSection, named name: String, in app: XCUIApplication) {
        XCTAssertTrue(ShellNavigator.open(section, in: app), "«\(section.rawValue)» never opened")
        Thread.sleep(forTimeInterval: 2)
        collapseSidebar(in: app)
        attach(app, named: name)
    }

    // MARK: Release page

    /// The first card of «Самое актуальное»: the hero with its ratings, the stars and the collection button.
    @MainActor
    private func captureRelease(in app: XCUIApplication) {
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» never came back")
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element("detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The release screen never opened"
        )
        Thread.sleep(forTimeInterval: 3)
        attach(app, named: "04-detail")
    }

    /// «Коллекции» and «Связанные релизы»: the two blocks that close the release page.
    ///
    /// A tvOS scroll view only moves for the focus, so the page is walked with Down until one of the
    /// collection tiles holds it: the tiles are the middle block, and the frame then carries the counter
    /// block above the franchise rail. «Работа над релизом» sits above them and cannot share a 1080 frame
    /// with both — two credit rows plus these two blocks measure ~1129 pt for the release on «Главная».
    @MainActor
    private func captureReleaseSections(in app: XCUIApplication) {
        let tile = element("detail.collectionTile.watching", in: app)
        for _ in 0 ..< 14 {
            if tile.exists, tile.hasFocus {
                break
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settle)
        }
        XCTAssertTrue(tile.exists, "The release page drew no «Коллекции» block")
        XCTAssertLessThan(tile.frame.minY, 400, "The remote never scrolled the page down to the blocks")
        // The franchise is one lazy request: the block closes the page when the service has one.
        _ = element("detail.relatedTitle", in: app).waitForExistence(timeout: 15)
        XCTAssertTrue(
            element("detail.collectionsTitle", in: app).exists,
            "The release page drew no «Коллекции» block"
        )
        Thread.sleep(forTimeInterval: settle)
        attach(app, named: "07-sections")
    }

    /// The episode panel behind «Смотреть»: a glass column over the page it belongs to.
    @MainActor
    private func captureEpisodePanel(in app: XCUIApplication) {
        XCTAssertTrue(focusPlayButton(in: app), "«Смотреть» never took focus")
        XCUIRemote.shared.press(.select)
        let panel = element("detail.episodePanel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: screenTimeout), "«Смотреть» did not open the episode panel")
        Thread.sleep(forTimeInterval: 2)
        attach(app, named: "08-episodes")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(UITestWait.forDisappearance(of: panel, timeout: 15), "Menu never closed the episode panel")
        Thread.sleep(forTimeInterval: settle)
    }

    // MARK: Account sections

    /// «Настройки» with the progress-sync switch, which is the newest thing on the screen.
    @MainActor
    private func captureSettings(in app: XCUIApplication) {
        popToTheShell(in: app)
        XCTAssertTrue(ShellNavigator.open(.settings, in: app), "«Настройки» never opened")
        let sync = element("settings.progressSync", in: app)
        XCTAssertTrue(sync.waitForExistence(timeout: screenTimeout), "«Настройки» drew no sync switch")
        collapseSidebar(in: app)
        for _ in 0 ..< 8 where !sync.hasFocus {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(sync.hasFocus, "Down never reached the progress-sync switch")
        Thread.sleep(forTimeInterval: settle)
        attach(app, named: "05-settings")
    }

    /// «Медиатека»: «Продолжить просмотр» with its progress bars, and the account rails under it.
    ///
    /// A fresh launch on the section, like «Главная»'s first one: the page then starts at its top, where the
    /// history rail is, and the account rails arrive afterwards without moving it.
    @MainActor
    private func captureLibrary(in app: XCUIApplication) {
        app.terminate()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.seedProgress]
        app.launchForTesting()

        XCTAssertTrue(
            element("library.screen", in: app).waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up"
        )
        let card = app.descendants(matching: .any).matching(identifier: "library.continueCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: loadTimeout), "«Медиатека» shows no history rail")
        // Right collapses the panel and moves focus into the rail: the state a viewer reads the screen in, and
        // the one that keeps the account's name and avatar out of the published image.
        collapseSidebar(in: app)
        // The account rails are one request each and sit under the history; the frame is better with the next
        // rail's title in it, and a TV without a session simply has none.
        _ = UITestWait.until(30) {
            element("library.rail.favorites", in: app).exists
                || element("library.rail.collection.watching", in: app).exists
        }
        XCTAssertFalse(ShellNavigator.panelRowIsFocused(in: app), "The sidebar never collapsed over «Медиатека»")
        XCTAssertLessThan(card.frame.minY, 400, "The history rail is not at the top of the page")
        Thread.sleep(forTimeInterval: settle)
        attach(app, named: "06-library")
    }

    // MARK: Navigation

    /// Collapses the sidebar when the focus is still in it: the panel's header names the account, and these
    /// frames are published.
    @MainActor
    private func collapseSidebar(in app: XCUIApplication) {
        guard ShellNavigator.panelRowIsFocused(in: app) else { return }
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: settle)
    }

    /// Leaves the release page for the shell, so the next section can be walked to. The first Menu may only
    /// uncover the transport bar or close a cover, so the press is repeated while the page is still there.
    @MainActor
    private func popToTheShell(in app: XCUIApplication) {
        let detail = element("detail.screen", in: app)
        for _ in 0 ..< 3 where detail.exists {
            XCUIRemote.shared.press(.menu)
            _ = UITestWait.forDisappearance(of: detail, timeout: 4)
        }
        XCTAssertFalse(detail.exists, "Menu never left the release page")
        Thread.sleep(forTimeInterval: settle)
    }

    /// Puts focus on «Смотреть», not on «Продолжить»: Select on «Продолжить» would start playback instead of
    /// opening the panel. Left walks the action row to its start, Up reaches the row from the blocks below.
    @MainActor
    private func focusPlayButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 12 {
            if isFocused("detail.playButton", in: app) {
                return true
            }
            if isFocused("detail.resumeButton", in: app) {
                XCUIRemote.shared.press(.right)
            } else if isFocused("detail.favoriteButton", in: app) {
                XCUIRemote.shared.press(.left)
            } else {
                XCUIRemote.shared.press(.up)
            }
            Thread.sleep(forTimeInterval: settle)
        }
        return isFocused("detail.playButton", in: app)
    }

    // MARK: Queries

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// Keeps the frame in the test report; the capture script turns the attachment into the JPEG.
    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
