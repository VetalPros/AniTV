import XCTest

/// The player's skip pill: one control, the owner's decision of 2026-12-06.
///
/// With auto-skip on the pill is «Пропустить опенинг/эндинг» with a five-second ring, it takes focus when the
/// offer appears, Select skips at once and the ring's zero skips by itself. With it off the same pill counts ten
/// seconds, at zero it simply goes and the picture stays where it is. There is no second «Смотреть» button and
/// no separate cancel action.
///
/// The pill is a `UIButton` inside the system player's `contentOverlayView`, so the responder chain is AVKit's
/// own: play/pause and the transport bar keep their first-party handling. The countdown runs in `PlayerModel`
/// and freezes with a paused picture; every timing-sensitive test shortens it through
/// `-uiTestingSkipCountdown`.
final class PlayerSkipUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30
    let hintTimeout: TimeInterval = 25
    let focusAttempts = 10
    let settleTimeout: TimeInterval = 0.8
    /// How long a pill is given to claim focus once it is on screen.
    let focusWindow: TimeInterval = 8

    // MARK: One pill

    /// The offer is a single control, it holds focus, and Select acts on it at once.
    @MainActor
    func testPillTakesFocusAndSelectSkipsImmediately() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtOpening,
                UITestLaunchArguments.pickEpisodeWithOpening,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.skipCountdown(30)
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertFalse(
            element(identifier: "player.watchButton", in: app).exists,
            "The row still draws a second «Смотреть» pill"
        )
        let end = try segmentEnd(in: app)
        XCTAssertTrue(waitForFocus(skip, in: app), "The skip pill never held focus")
        attach(app, named: "player-pill-focused")

        // Straight from the focused pill: reading the playhead first would open the transport bar and take the
        // focus away, which is the bug this test exists to catch.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: hintTimeout),
            "Select on the focused pill did not skip the opening"
        )
        attach(app, named: "player-pill-after-press")
        let after = playhead(in: app)
        XCTAssertNotNil(after, "The player does not expose its playhead after the skip")
        if let after {
            XCTAssertGreaterThanOrEqual(after, Int(end) - 2, "The press did not move the playhead past \(end)s")
        }
    }

    /// With the setting off the ring is an offer: it runs out, the pill goes, nothing is skipped.
    @MainActor
    func testCountdownExpiryDismissesThePillWithoutSkipping() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtOpening,
                UITestLaunchArguments.pickEpisodeWithOpening,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.skipCountdown(1.5)
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertTrue(waitForFocus(skip, in: app), "The skip pill never held focus")
        let end = try segmentEnd(in: app)
        attach(app, named: "player-pill-before-expiry")

        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: 15),
            "The pill did not go away on its own after the countdown"
        )
        attach(app, named: "player-pill-expired")

        // Still inside the same segment, and still no pill: the offer must not return.
        Thread.sleep(forTimeInterval: 6)
        XCTAssertFalse(skip.exists, "The offer came back after it expired inside the same segment")
        XCTAssertEqual(try segmentEnd(in: app), end, "The playhead left the segment although nothing skipped it")
        let after = playhead(in: app)
        XCTAssertNotNil(after, "The player does not expose its playhead")
        if let after {
            XCTAssertLessThan(after, Int(end), "The countdown skipped although the setting is off (\(after)s)")
        }
    }

    // MARK: Play/pause without the transport bar

    /// Play/pause belongs to the player, not to the overlay: the first press of the remote on a fresh episode is
    /// the play/pause button, the picture pauses and the ring freezes — and the transport bar stays closed, so
    /// the pause never needed the interface.
    @MainActor
    func testPlayPauseFreezesTheCountdownWithoutOpeningTheBar() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtOpening,
                UITestLaunchArguments.pickEpisodeWithOpening,
            ]
                + UITestLaunchArguments.skipCountdown(30)
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        try requirePill(skip, kind: .opening)
        // The start position is reached by a real seek; pausing before it has settled resumes from the wrong
        // place. Three seconds of playback put the pause in the middle of the segment, where a viewer's is.
        Thread.sleep(forTimeInterval: 3)
        guard countdown(in: app) != nil else {
            throw XCTSkip("The pill exposes no countdown, so the pause cannot be read from the ring")
        }
        XCTAssertFalse(transportBarIsUp(in: app), "The bar was open before the first press, so this proves nothing")

        XCUIRemote.shared.press(.playPause)
        // The press and the pause inside the player are not the same instant: the tick already in flight lands
        // after the button goes down. The reading that must hold is the settled one.
        Thread.sleep(forTimeInterval: 1.5)
        guard let paused = countdown(in: app) else {
            XCTFail("The pill went away when the picture was paused")
            return
        }
        XCTAssertFalse(transportBarIsUp(in: app), "Play/pause opened the transport bar instead of just pausing")
        Thread.sleep(forTimeInterval: 2.5)
        let stillPaused = countdown(in: app)
        XCTAssertEqual(stillPaused, paused, "The ring moved while the picture was paused")
        XCTAssertTrue(skip.exists, "The pill went away while the picture was paused")
        attach(app, named: "player-pill-paused")

        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(
            UITestWait.until(6) { (countdown(in: app) ?? paused) < paused },
            "The countdown did not resume after the picture did"
        )
        attach(app, named: "player-pill-resumed")
    }

    // MARK: Leaving the segment

    /// The pill belongs to its segment: once the playhead plays out of the opening, it goes away by itself and
    /// nothing skips. The start is pinned a few seconds before the end of the opening this feed publishes, so
    /// the boundary passes while the test watches instead of eighty seconds later.
    @MainActor
    func testPlayheadLeavingTheSegmentTakesThePill() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.pickEpisodeWithOpening,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.startAt(130)
                + UITestLaunchArguments.skipCountdown(60)
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        guard skip.waitForExistence(timeout: 10) else {
            throw XCTSkip("The opening of this feed's episode does not reach 130 s, so its end cannot be watched")
        }
        let end = try segmentEnd(in: app)
        XCTAssertGreaterThan(end, 130, "The start is already past the opening it was meant to be inside")
        let boundary = TimeInterval(end - 130 + 6) + hintTimeout
        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: boundary),
            "The pill stayed after the playhead left the opening at \(end)s"
        )
        XCTAssertNil(readProbe(in: app)?.segmentEnd, "The player still reports the segment as active")
        attach(app, named: "player-pill-left-segment")
    }
}
