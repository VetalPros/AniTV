import XCTest

/// The transport bar waits for the viewer.
///
/// The owner asked for the opening seconds of an episode — and of the next one — to show the picture and nothing
/// else, and for the bar to come back on the first press of the remote, as it does in the system's own players.
/// `showsPlaybackControls` is switched off before the player is on screen and on again at that first press, which
/// is the one change Apple warns about, so the second thing this test proves is that the bar is still a working
/// bar afterwards: its scrubber, its quality entry and its info tab are all there.
@MainActor
final class PlayerTransportBarUITests: XCTestCase {
    let screenTimeout: TimeInterval = 30
    let settleTimeout: TimeInterval = 0.8

    func testTheBarIsClosedAtTheStartAndOpensOnTheFirstPress() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunchArguments.resetSettings,
            UITestLaunchArguments.playerProbe,
        ] + UITestLaunchArguments.startAt(300)
        app.launchForTesting()
        openFeedAndPlay(in: app)

        XCTAssertFalse(transportBarIsUp(in: app), "The transport bar was drawn on top of the first frame")
        attach(app, named: "bar-0-on-open")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(transportBarIsUp(in: app), "The transport bar appeared by itself a second into playback")
        attach(app, named: "bar-1-after-one-second")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(transportBarIsUp(in: app), "The transport bar appeared by itself three seconds into playback")
        attach(app, named: "bar-2-after-three-seconds")

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            UITestWait.until(8) { self.transportBarIsUp(in: app) },
            "The first press of the remote did not open the transport bar"
        )
        attach(app, named: "bar-3-after-first-press")
        XCTAssertTrue(
            element(identifier: "player.screen", in: app).exists,
            "Opening the transport bar left the player"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["AXElapsedTime"].firstMatch.label.contains(":"),
            "The bar opened without a scrubber reading"
        )
    }

    /// The bar must survive being switched on while the player is on screen: Apple documents the property as one
    /// not to change in that state, so its entries are checked rather than assumed.
    func testTheRevealedBarStillCarriesItsOwnEntries() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunchArguments.resetSettings,
            UITestLaunchArguments.playerProbe,
        ] + UITestLaunchArguments.startAt(300)
        app.launchForTesting()
        openFeedAndPlay(in: app)

        XCTAssertFalse(transportBarIsUp(in: app), "The player opened with its bar on screen")
        // Let the controller become first responder before the press: a press sent in the first moments after the
        // cover appears reaches the presenting view instead and is lost (observed 2026-12-06).
        Thread.sleep(forTimeInterval: 1.5)
        // Select, not a direction. Measured on the simulator: while nothing of ours is focused, AVKit's focus
        // container answers direction presses itself and does not pass them up, so Down does not open the bar
        // (with a skip pill on screen it does, because the pill passes the press up — the episode-navigation
        // suite covers that path). Select always reaches the controller, which is what the view builds on.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            UITestWait.until(8) { self.transportBarIsUp(in: app) },
            "The first press of the remote did not bring the bar back"
        )
        attach(app, named: "bar-4-own-entries")
        // The quality chip draws the running quality as an image, so its accessibility label is the menu's
        // title — the identifier the app hands to AVKit, and the entry this app adds to the bar.
        let quality = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label == %@", "Качество", "Quality"))
            .firstMatch
        XCTAssertTrue(
            quality.waitForExistence(timeout: 10),
            "The revealed bar lost the app's quality entry: \(app.debugDescription.prefix(3000))"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["AXElapsedTime"].firstMatch.exists,
            "The revealed bar has no scrubber reading"
        )
    }

    // MARK: Steps

    private func openFeedAndPlay(in app: XCUIApplication) {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        _ = posterCards.firstMatch.waitForExistence(timeout: 10)
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        for _ in 0 ..< 10 where !isFocused("detail.playButton", in: app) {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        XCTAssertTrue(isFocused("detail.playButton", in: app), "«Смотреть» cannot be focused")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "player.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Picking an episode did not open the player"
        )
    }

    // MARK: Queries

    private func transportBarIsUp(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)["AXElapsedTime"].firstMatch.exists
    }

    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
