import XCTest

/// The auto-skip-on half of `PlayerSkipUITests`: five seconds, «Смотреть» on the left and focused, «Пропустить»
/// with the ring on the right.
///
/// Split into its own file because the class had grown past the lint limit, the same way the support helpers
/// are split out.
@MainActor
extension PlayerSkipUITests {
    // MARK: Auto-skip on: «Смотреть» on the left, focused; five seconds

    func testAutoSkipPillCountsDownAndSkipsAtZero() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtOpening,
                UITestLaunchArguments.pickEpisodeWithOpening,
            ]
                + UITestLaunchArguments.skipCountdown(5)
        )
        XCTAssertTrue(
            setSwitch(identifier: "settings.openings", on: true, in: app),
            "Could not turn on opening auto-skip"
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertTrue(
            watch.waitForExistence(timeout: hintTimeout),
            "With auto-skip on the row still offers «Смотреть» — it is the pill on the left"
        )
        XCTAssertTrue(
            waitForFocus(watch, in: app),
            "With auto-skip on «Смотреть» is the leading pill, so focus has to start there"
        )
        XCTAssertFalse(skip.hasFocus, "Focus started on the trailing skip pill instead of the leading one")
        let first = countdown(in: app)
        XCTAssertNotNil(first, "The ring inside the pill exposes no seconds left")
        attach(app, named: "player-auto-skip-countdown")
        if let first {
            XCTAssertTrue(
                UITestWait.until(4) { (countdown(in: app) ?? first) < first },
                "The countdown did not move: the ring stood at \(first)s"
            )
        }
        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: hintTimeout),
            "The pill did not skip the opening when its countdown ran out"
        )
        let after = playhead(in: app)
        XCTAssertNotNil(after, "The player does not expose its playhead after the skip")
        if let after {
            XCTAssertGreaterThanOrEqual(after, 20, "The countdown did not move the playhead (\(after)s)")
        }
        attach(app, named: "player-auto-skip-after")
    }

    /// The whole point of the layout: the leading pill answers Select, and the pill beside it is one press away.
    func testAutoSkipOnLeadingWatchTakesSelectAndTheSkipPillIsOnePressAway() throws {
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
        XCTAssertTrue(setSwitch(identifier: "settings.openings", on: true, in: app), "Could not turn on auto-skip")
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertTrue(watch.waitForExistence(timeout: hintTimeout), "The leading «Смотреть» was not drawn")
        let end = try segmentEnd(in: app)
        XCTAssertTrue(waitForFocus(watch, in: app), "«Смотреть» never held focus although it leads the row")
        attach(app, named: "player-auto-on-focus-watch")

        // Select acts on the pill that holds focus: «Смотреть», which takes the offer away without skipping.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            waitForDisappearance(of: watch, timeout: hintTimeout),
            "Select on the focused «Смотреть» did not take the offer away"
        )
        XCTAssertFalse(skip.exists, "The skip pill stayed after «Смотреть» was pressed")
        attach(app, named: "player-auto-on-after-watch")
        let after = playhead(in: app)
        XCTAssertNotNil(after, "The player does not expose its playhead after «Смотреть»")
        if let after {
            XCTAssertLessThan(after, Int(end), "«Смотреть» moved the playhead as if it had skipped (\(after)s)")
        }
    }

    func testRightThenSelectOnTheSkipPillSkipsImmediately() throws {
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
        XCTAssertTrue(setSwitch(identifier: "settings.openings", on: true, in: app), "Could not turn on auto-skip")
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .opening)
        let end = try segmentEnd(in: app)
        XCTAssertTrue(
            waitForFocus(watch, in: app),
            "Focus did not start on the leading «Смотреть»"
        )
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(
            waitForFocus(skip, in: app),
            "Right did not move focus from «Смотреть» to the skip pill"
        )
        attach(app, named: "player-auto-on-focus-skip")

        // The press happens straight from the focused pill: reading the playhead first would open the
        // transport bar and take focus away, which is the exact bug this test exists to catch.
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
}
