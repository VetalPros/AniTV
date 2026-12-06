import XCTest

/// How the pills look the first moment they are on screen.
///
/// The owner saw the skip pill arrive as a small rounded rectangle and become a capsule a second or two later:
/// the button was on screen before its configuration and its layout, and a 24 pt tall glass body is a rounded
/// rectangle, not a capsule. Measured in the `PlayerFocus` log of 2026-12-06, the pill was focused at
/// 60×24 pt and only later laid out at 263×52 pt.
///
/// The fix is ordering, not styling: the row is configured completely and laid out before the frame that shows
/// it. What a test can assert is the geometry of the very first sight — a pill that is still the default body
/// would be under 100 pt wide and under 30 pt tall.
@MainActor
final class PlayerSkipPillAppearanceUITests: XCTestCase {
    let screenTimeout: TimeInterval = 30
    let hintTimeout: TimeInterval = 25
    let settleTimeout: TimeInterval = 0.8

    func testThePillsAreCompleteWhenTheyAppear() throws {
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
        let watch = element(identifier: "player.watchButton", in: app)
        guard skip.waitForExistence(timeout: hintTimeout) else {
            throw XCTSkip("This feed's episode has no opening to offer")
        }
        XCTAssertTrue(watch.waitForExistence(timeout: 5), "The second pill is not on screen")
        attach(app, named: "pills-first-sight")

        // Both pills are laid out at their final size in the first layout pass: no default button body.
        for pill in [skip, watch] {
            XCTAssertGreaterThan(
                pill.frame.width,
                150,
                "«\(pill.label)» was on screen at \(pill.frame.width) pt wide, the size of an unconfigured button"
            )
            XCTAssertGreaterThan(
                pill.frame.height,
                40,
                "«\(pill.label)» was on screen at \(pill.frame.height) pt tall, the size of an unconfigured button"
            )
        }
        // The ring makes the skip pill the taller of the two; the row keeps them centred on one line.
        XCTAssertEqual(
            skip.frame.midY,
            watch.frame.midY,
            accuracy: 1.5,
            "The two pills are not on one line"
        )
        // The setting is off, so «Пропустить» leads and «Смотреть» follows it.
        XCTAssertGreaterThan(
            watch.frame.minX,
            skip.frame.maxX,
            "«Смотреть» is not to the right of the leading skip pill"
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
