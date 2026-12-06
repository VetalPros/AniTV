import XCTest

/// The player's skip pills: one pill with a countdown when the setting skips by itself, two pills when it does
/// not, and the remote reaching every one of them.
///
/// The pills live inside `AVPlayerViewController.contentOverlayView` as `UIButton`s, because that is the only
/// shape that takes focus with the remote. The countdown runs in `PlayerModel` and freezes with a paused
/// picture; every timing-sensitive test shortens it through `-uiTestingSkipCountdown`.
final class PlayerSkipUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30
    let hintTimeout: TimeInterval = 25
    let focusAttempts = 10
    let settleTimeout: TimeInterval = 0.8
    /// How long a pill is given to claim focus once it is on screen.
    let focusWindow: TimeInterval = 8

    // MARK: Auto-skip on: one pill, five seconds

    @MainActor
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
        try requirePill(skip, kind: .opening)
        XCTAssertFalse(
            element(identifier: "player.watchButton", in: app).exists,
            "«Смотреть» was offered although the opening skips by itself"
        )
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

    @MainActor
    func testPressingThePillSkipsImmediately() throws {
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
        try requirePill(skip, kind: .opening)
        let end = try segmentEnd(in: app)
        XCTAssertTrue(waitForFocus(skip, in: app), "The pill never held focus, so Select could not act on it")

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

    // MARK: Auto-skip off: two pills, ten seconds

    @MainActor
    func testBothPillsTakeFocusAndSelectActsOnWatch() throws {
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
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertTrue(watch.waitForExistence(timeout: hintTimeout), "The second pill «Смотреть» was not drawn")
        XCTAssertTrue(
            watch.label.localizedCaseInsensitiveContains("Смотреть"),
            "The second pill is worded «\(watch.label)», expected «Смотреть»"
        )
        let end = try segmentEnd(in: app)
        XCTAssertTrue(waitForFocus(skip, in: app), "The skip pill never held focus")
        attach(app, named: "player-pills-focus-skip")

        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitForFocus(watch, in: app), "Right did not move focus to «Смотреть»")
        attach(app, named: "player-pills-focus-watch")

        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitForFocus(skip, in: app), "Left did not move focus back to the skip pill")

        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitForFocus(watch, in: app), "Focus did not return to «Смотреть»")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: hintTimeout),
            "Select on «Смотреть» left the pills on screen"
        )
        XCTAssertFalse(watch.exists, "Select on «Смотреть» left the second pill on screen")
        attach(app, named: "player-pills-after-watch")

        let after = playhead(in: app)
        XCTAssertNotNil(after, "The player does not expose its playhead after «Смотреть»")
        if let after {
            XCTAssertLessThan(after, Int(end), "«Смотреть» moved the playhead as if it had skipped (\(after)s)")
        }
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(skip.exists, "The offer came back after «Смотреть» was chosen")
    }

    @MainActor
    func testCountdownExpiryDismissesBothPillsWithoutSkipping() throws {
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
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .opening)
        XCTAssertTrue(watch.exists, "The second pill «Смотреть» was not drawn")
        let end = try segmentEnd(in: app)
        attach(app, named: "player-pills-before-expiry")

        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: 15),
            "The pills did not go away on their own after the countdown"
        )
        XCTAssertFalse(watch.exists, "«Смотреть» stayed on screen after the countdown ran out")
        attach(app, named: "player-pills-expired")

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

    @MainActor
    func testPauseFreezesTheCountdown() throws {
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

        XCUIRemote.shared.press(.playPause)
        // The press and the pause inside the player are not the same instant: the tick already in flight lands
        // after the button goes down. The reading that must hold is the settled one.
        Thread.sleep(forTimeInterval: 1.5)
        guard let paused = countdown(in: app) else {
            XCTFail("The pill went away when the picture was paused")
            return
        }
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
        attach(app, named: "player-pills-left-segment")
    }

    // MARK: Ending

    @MainActor
    func testEndingAutoSkipCountsDownAndOffersTheNextEpisode() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtEnding,
                UITestLaunchArguments.pickEpisodeWithShortEnding,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.skipCountdown(2)
        )
        XCTAssertTrue(
            setSwitch(identifier: "settings.endings", on: true, in: app),
            "Could not turn on ending auto-skip"
        )
        // The offer only exists when autoplay will not continue by itself; a fresh install autoplays.
        XCTAssertTrue(
            setSwitch(identifier: "settings.autoplay", on: false, in: app),
            "Could not turn autoplay off so the ending offer is shown"
        )
        openFeedAndPlay(in: app)

        // The ending first offers its own countdown pill; once that runs out the same pill turns into the
        // next-episode offer, so the label is what is waited for, not the element.
        let skip = element(identifier: "player.skipButton", in: app)
        XCTAssertTrue(skip.waitForExistence(timeout: hintTimeout), "The ending offered no skip pill at all")
        let offered = waitForLabel(containing: "Следующая", of: skip, timeout: 30)
        if !offered, !skip.exists {
            throw XCTSkip(
                "The episode played here has no next playable episode, so nothing is offered after the credits"
            )
        }
        XCTAssertTrue(
            offered,
            "After the ending was skipped the player offers «\(skip.label)», expected «Следующая серия»"
        )
        attach(app, named: "player-ending-offer-next")

        let before = try requireProbe(in: app)
        XCTAssertTrue(waitForFocus(skip, in: app), "«Следующая серия» never held focus")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            waitForEpisode(otherThan: before.episode, in: app, timeout: screenTimeout),
            "Select on «Следующая серия» did not start the next episode"
        )
        attach(app, named: "player-ending-offer-started")

        // The switches go back through a relaunch: after an episode switch the player cover does not always
        // close in the simulator, and the suite's reset argument restores the shipped defaults at launch.
        app.terminate()
        app.launchForTesting()
    }

    @MainActor
    func testEndingWatchDismissesWithoutPlayingTheNextEpisode() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtEnding,
                UITestLaunchArguments.pickEpisodeWithShortEnding,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.skipCountdown(30)
        )
        XCTAssertTrue(setSwitch(identifier: "settings.autoplay", on: false, in: app), "Could not turn autoplay off")
        openFeedAndPlay(in: app)

        let start = try requireProbe(in: app)
        let skip = element(identifier: "player.skipButton", in: app)
        let watch = element(identifier: "player.watchButton", in: app)
        try requirePill(skip, kind: .ending)
        XCTAssertTrue(watch.waitForExistence(timeout: hintTimeout), "The ending offered no «Смотреть»")
        attach(app, named: "player-ending-two-pills")

        XCTAssertTrue(waitForFocus(skip, in: app), "The ending's skip pill never held focus")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitForFocus(watch, in: app), "Right did not reach the ending's «Смотреть»")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            waitForDisappearance(of: skip, timeout: hintTimeout),
            "«Смотреть» left the ending pills on screen"
        )

        Thread.sleep(forTimeInterval: 6)
        let after = try requireProbe(in: app)
        XCTAssertEqual(after.episode, start.episode, "«Смотреть» started the next episode")
        XCTAssertEqual(after.ended, start.ended, "«Смотреть» ran the ending through to the end")

        XCTAssertTrue(setSwitch(identifier: "settings.autoplay", on: true, in: app), "Could not turn autoplay back on")
    }
}
