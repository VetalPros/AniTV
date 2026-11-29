import XCTest

/// Captures the screenshots `README.md` links to, on the current build and the live AniLiberty API.
///
/// One pass over the journey the README describes: «Главная» rails, the release card with its ratings,
/// stars and collections, the episode grid and picker, the player and its quality menu, and the episode
/// progress a short playback leaves behind. The images are the deliverable; the assertions only prove
/// each state is really on display before it is captured. Nothing that is captured carries a debug
/// caption — the freshness probe draws nothing, and the skip hint is shortened to a second through a
/// launch argument so it cannot land in the player frame.
final class ReadmeShotsUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settle: TimeInterval = 0.8

    /// The five statuses a collection menu offers, in the order it draws them, and the destructive row.
    private let collectionRows = ["PLANNED", "WATCHED", "WATCHING", "POSTPONED", "ABANDONED"]

    @MainActor
    func testCaptureHomeDetailAndPlayer() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.resetSettings]
            + UITestLaunchArguments.hintLifetime(1)
        app.launch()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Новинки» rail never appeared"
        )
        // The favourites rail is the second half of «Главная»; wait for it, but a signed-out simulator
        // simply has none and the first rail is still a valid «Главная».
        _ = app.descendants(matching: .any)["home.rail.favorites"].firstMatch.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 1.5)
        // The app opens with focus in the sidebar, which shows the account's name above the rows. One
        // press Right moves focus into the content and collapses the panel, the state a viewer reads the
        // rails in — and the one that keeps the account name out of the published image.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        capture(app, named: "feed")

        // Capturing the card needs an account: the collection menu, the stars and the favourite counter
        // are all account surfaces. A runner without one (CI) skips instead of failing, like the other
        // account-dependent suites.
        try XCTSkipIf(
            ShellNavigator.accountSignedIn(in: app) != true,
            "The simulator has no account: the collection menu, the stars and the favourite counter need one"
        )
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» was not reachable after reading the header")

        openFirstRelease(in: app)
        Thread.sleep(forTimeInterval: 2.5)
        capture(app, named: "detail")

        captureFavorite(in: app)
        captureCollection(in: app)
        captureRating(in: app)

        XCTAssertTrue(focusEpisodeCard(in: app), "Down never reached the episode grid")
        // Step to the next row so this frame is the grid itself, not the same first-card view the
        // progress capture shows after playback.
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.2)
        capture(app, named: "episodes")

        XCTAssertTrue(focusPlayButton(in: app), "«Смотреть» cannot be focused with the remote")
        XCUIRemote.shared.press(.select)
        let picker = element("episodePicker.screen", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: screenTimeout), "«Смотреть» did not open the episode picker")
        Thread.sleep(forTimeInterval: 1)
        capture(app, named: "episode-picker")

        XCUIRemote.shared.press(.select)
        let player = element("player.screen", in: app)
        XCTAssertTrue(player.waitForExistence(timeout: screenTimeout), "Picking an episode did not open the player")
        // Let the episode play untouched: a Select while the controls are hidden toggles play/pause, and
        // the position only passes the Kit's 15-second resume threshold while the stream is running.
        Thread.sleep(forTimeInterval: 20)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        capture(app, named: "player")

        captureQuality(in: app)
        leavePlayer(in: app)
        XCTAssertFalse(element("player.screen", in: app).exists, "Menu never dismissed the player")

        // The player stores a position every few seconds; the detail reads it back on dismissal, so the
        // grid can only show the bar after the screen has refreshed.
        let resume = element("detail.resumeButton", in: app)
        XCTAssertTrue(resume.waitForExistence(timeout: screenTimeout), "No «Продолжить» after a short playback")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(focusEpisodeCard(in: app), "Down never reached the episode grid after playback")
        Thread.sleep(forTimeInterval: 1.5)
        capture(app, named: "detail-progress")
    }

    // MARK: Detail states

    /// The heart, focused, with the community counter beside it.
    @MainActor
    private func captureFavorite(in app: XCUIApplication) {
        XCTAssertTrue(focus("detail.favoriteButton", in: app, pressing: .right), "Right never reached the heart")
        capture(app, named: "detail-favorite")
    }

    /// The open collection menu, with the current status ticked and «Убрать из коллекций» at the bottom.
    ///
    /// A release in no collection has no tick and no removal row, so the test puts the release into
    /// «Смотрю» first and takes it back out afterwards — the account is touched and restored.
    @MainActor
    private func captureCollection(in app: XCUIApplication) {
        guard focusCollectionButton(in: app), openCollectionMenu(in: app) else {
            XCTFail("«В коллекцию» did not open its native menu")
            return
        }
        let original = collectionValue(in: app)
        if original == nil {
            guard choose(row: "WATCHING", in: app) else {
                XCTFail("The menu did not accept «Смотрю»")
                return
            }
            guard focusCollectionButton(in: app), openCollectionMenu(in: app) else {
                XCTFail("The collection menu did not reopen")
                return
            }
        }
        capture(app, named: "detail-collections")

        if original != nil {
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: 1)
            return
        }
        guard choose(row: "collectionMenu.remove", in: app) else {
            XCTFail("«Убрать из коллекций» did not clear the release")
            return
        }
    }

    /// The ten stars with the fourth under focus: stars 1–4 are filled as the preview the design uses.
    /// Nothing is selected, so the saved score is left untouched.
    @MainActor
    private func captureRating(in app: XCUIApplication) {
        XCTAssertTrue(focusPlayButton(in: app), "The hero actions lost focus")
        var reached = false
        for _ in 0 ..< 6 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settle)
            if focusedStar(in: app) != nil {
                reached = true
                break
            }
        }
        guard reached else {
            XCTFail("Down never entered the star row")
            return
        }
        for _ in 0 ..< 12 where focusedStar(in: app) != 1 {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: settle)
        }
        for _ in 0 ..< 3 {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settle)
        }
        XCTAssertEqual(focusedStar(in: app), 4, "Focus did not settle on the fourth star")
        capture(app, named: "detail-rating")
        XCUIRemote.shared.press(.up)
    }

    // MARK: Player

    /// Opens the system quality menu and keeps the frame with every stream it offers.
    @MainActor
    private func captureQuality(in app: XCUIApplication) {
        let entry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", ["Качество", "Quality"])).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: screenTimeout), "The transport bar has no quality entry")
        let cycle: [XCUIRemote.Button] = [.right, .down, .left, .up]
        for step in 0 ..< cycle.count * 3 where !(entry.exists && entry.hasFocus) {
            XCUIRemote.shared.press(cycle[step % cycle.count])
            Thread.sleep(forTimeInterval: 0.8)
        }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        capture(app, named: "quality")
        XCUIRemote.shared.press(.menu)
    }

    /// Presses Menu until the player cover is gone; the first press may only hide the transport bar.
    ///
    /// The detail screen stays in the accessibility tree behind the cover, so waiting for it to appear
    /// would report the player as already closed.
    @MainActor
    private func leavePlayer(in app: XCUIApplication) {
        let player = element("player.screen", in: app)
        for _ in 0 ..< 4 where player.exists {
            XCUIRemote.shared.press(.menu)
            _ = UITestWait.forDisappearance(of: player, timeout: 3)
        }
    }

    // MARK: Navigation

    @MainActor
    private func openFirstRelease(in app: XCUIApplication) {
        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: loadTimeout), "No poster card in the feed")
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element("detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "hasFocus == 1 AND identifier IN %@",
                    ["detail.playButton", "detail.resumeButton"]
                )
            ).firstMatch.waitForExistence(timeout: screenTimeout),
            "The hero actions never took focus"
        )
    }

    /// Presses Down until an episode card holds focus, i.e. until the grid has been scrolled into view.
    @MainActor
    private func focusEpisodeCard(in app: XCUIApplication) -> Bool {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard")).firstMatch
        for _ in 0 ..< 9 {
            if focused.exists {
                return true
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.8)
        }
        return focused.exists
    }

    /// Puts focus on «Смотреть»/«Продолжить»: left walks the action row to its start, and Up reaches the
    /// row from the stars or the grid.
    @MainActor
    private func focusPlayButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 12 {
            if isFocused("detail.playButton", in: app) {
                return true
            }
            if isFocused("detail.resumeButton", in: app) {
                XCUIRemote.shared.press(.right)
            } else if collectionHasFocus(in: app) || isFocused("detail.favoriteButton", in: app) {
                XCUIRemote.shared.press(.left)
            } else {
                XCUIRemote.shared.press(.up)
            }
            Thread.sleep(forTimeInterval: settle)
        }
        return isFocused("detail.playButton", in: app)
    }

    @MainActor
    private func focus(_ identifier: String, in app: XCUIApplication, pressing button: XCUIRemote.Button) -> Bool {
        for _ in 0 ..< 6 {
            if isFocused(identifier, in: app) {
                return true
            }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: settle)
        }
        return isFocused(identifier, in: app)
    }

    @MainActor
    private func focusCollectionButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 4 {
            if collectionHasFocus(in: app) {
                return true
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settle)
        }
        return collectionHasFocus(in: app)
    }

    /// The menu's focusable element is an anonymous container around its label, so the geometry of the
    /// identified button is what proves it holds focus.
    @MainActor
    private func collectionHasFocus(in app: XCUIApplication) -> Bool {
        let button = element("detail.collectionButton", in: app)
        guard button.exists else { return false }
        if button.hasFocus {
            return true
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        return focused.exists && focused.frame.intersects(button.frame)
    }

    // MARK: Collection menu

    @MainActor
    private func openCollectionMenu(in app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.select)
        return UITestWait.until(12) { menuIsOpen(in: app) }
    }

    @MainActor
    private func menuIsOpen(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", collectionRows.map { "collectionMenu.option.\($0)" }))
            .firstMatch.exists
    }

    /// Focuses a menu cell by walking the popup from its top, then selects it and waits for it to close.
    @MainActor
    private func choose(row identifier: String, in app: XCUIApplication) -> Bool {
        let cell = app.collectionViews
            .containing(.any, identifier: identifier).firstMatch
            .cells.containing(.any, identifier: identifier).firstMatch
        guard cell.waitForExistence(timeout: 12) else { return false }
        for _ in 0 ..< 8 {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        let index = collectionRows.firstIndex(of: identifier) ?? collectionRows.count
        for _ in 0 ..< index {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard cell.hasFocus else { return false }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        return UITestWait.until(12) { !menuIsOpen(in: app) }
    }

    @MainActor
    private func collectionValue(in app: XCUIApplication) -> String? {
        guard let value = element("detail.collectionButton", in: app).value as? String, !value.isEmpty else {
            return nil
        }
        return value
    }

    // MARK: Queries

    @MainActor
    private func focusedStar(in app: XCUIApplication) -> Int? {
        let focused = app.descendants(matching: .any).matching(
            NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH %@", "detail.ratingStar.")
        ).firstMatch
        guard focused.exists else { return nil }
        return Int(focused.identifier.dropFirst("detail.ratingStar.".count))
    }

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
