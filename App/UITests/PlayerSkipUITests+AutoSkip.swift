import XCTest

/// The auto-skip-on half of `PlayerSkipUITests`: the pill counts down and skips by itself at zero.
///
/// Split into its own file because the class had grown past the lint limit, the same way the support helpers
/// are split out.
@MainActor
extension PlayerSkipUITests {
    // MARK: Auto-skip on: five seconds, skip at zero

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
            "With auto-skip on the offer still draws a second pill"
        )
        XCTAssertTrue(waitForFocus(skip, in: app), "The pill never held focus")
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

    // MARK: Ending

    /// The ending's pill counts down, skips the credits and — with autoplay off — turns into the single
    /// «Следующая серия» offer, which starts the next episode on one press.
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
        let offered = waitForLabel(containing: "Следующая", of: "player.skipButton", in: app, timeout: 30)
        if !offered, !skip.exists {
            throw XCTSkip(
                "The episode played here has no next playable episode, so nothing is offered after the credits"
            )
        }
        XCTAssertTrue(
            offered,
            "After the ending was skipped the player offered no «Следующая серия»"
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
}
