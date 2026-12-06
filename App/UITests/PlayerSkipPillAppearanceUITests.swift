import XCTest

/// How the pill looks the first moment it is on screen.
///
/// The owner saw the skip pill arrive as a small rounded rectangle and become a capsule a second or two later:
/// the button was on screen before its configuration and its layout, and a 24 pt tall glass body is a rounded
/// rectangle, not a capsule. Measured in the `PlayerFocus` log of 2026-12-06, the pill was focused at
/// 60×24 pt and only later laid out at 263×52 pt.
///
/// The fix is ordering, not styling: the pill is configured completely and laid out before the frame that shows
/// it. What a test can assert is the geometry of the very first sight — a pill that is still the default body
/// would be under 100 pt wide and under 30 pt tall. The three attachments are the first frames of the offer:
/// immediately, 100 ms and 300 ms after the pill is found.
@MainActor
final class PlayerSkipPillAppearanceUITests: XCTestCase {
    let screenTimeout: TimeInterval = 30
    let hintTimeout: TimeInterval = 25
    let settleTimeout: TimeInterval = 0.8

    func testThePillIsCompleteWhenItAppears() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunchArguments.resetSettings,
            UITestLaunchArguments.startAtOpening,
            UITestLaunchArguments.pickEpisodeWithOpening,
        ] + UITestLaunchArguments.skipCountdown(60)
        app.launchForTesting()
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        guard skip.waitForExistence(timeout: hintTimeout) else {
            throw XCTSkip("This feed's episode has no opening to offer")
        }
        XCTAssertFalse(
            element(identifier: "player.watchButton", in: app).exists,
            "A second pill is on screen, but the offer is one control"
        )
        attach(app, named: "pill-frame-0ms")
        Thread.sleep(forTimeInterval: 0.1)
        attach(app, named: "pill-frame-100ms")
        Thread.sleep(forTimeInterval: 0.2)
        attach(app, named: "pill-frame-300ms")

        // Laid out at its final size: no default button body, no small rounded rectangle on the first frames.
        XCTAssertGreaterThan(
            skip.frame.width,
            150,
            "The pill was on screen at \(skip.frame.width) pt wide, the size of an unconfigured button"
        )
        XCTAssertGreaterThan(
            skip.frame.height,
            40,
            "The pill was on screen at \(skip.frame.height) pt tall, the size of an unconfigured button"
        )
    }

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
