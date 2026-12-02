import XCTest

/// End-to-end proof that a position survives leaving the player and coming back: play a bit, leave,
/// reopen the same release and continue from where the viewer stopped.
///
/// The whole loop is real — the player writes the position through the Kit store into the app's
/// `UserDefaults`, the detail screen reads it back — and every fact is read from the screen instead of being
/// assumed: the position comes from the system transport bar, and the reopened page is checked to be the
/// release whose card was opened. The playback wait is deliberately not a wall-clock sleep: the simulator
/// advances the stream slower than the clock, so twenty seconds of waiting can leave the stream short of the
/// Kit's 15-second resume threshold.
///
/// Like the other UI tests it drives the focus engine with `XCUIRemote`, because the touch APIs are
/// unavailable on tvOS.
final class DetailResumeUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30
    let focusAttempts = 6
    /// Presses a step may repeat when the remote channel drops one.
    let pressAttempts = 3
    let settleTimeout: TimeInterval = 1.0

    /// How long the player is given to prove that the stream advances at all.
    let playbackTimeout: TimeInterval = 150

    /// Seconds of the **stream** the first pass has to play.
    ///
    /// The Kit's resume threshold is 15 s, and the player writes a position every 5 s, so leaving just past it
    /// means the last *periodic* save is usually still under the threshold: «Продолжить» can then only appear
    /// if the player's **final** write is in the store before the screen reads it. That is the race this test
    /// guards — the player writes the last position and dismisses itself only after that write is finished.
    let resumeThreshold = 16

    @MainActor
    func testPlayingEpisodeOffersResumeAtTheSavedPosition() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        let cardLabel = openFirstRelease(in: app)

        startPlaybackFromTheBeginning(in: app)
        let reached = waitForPlayhead(in: app, past: resumeThreshold)
        if !reached {
            attach(app, named: "player-never-advanced")
        }
        XCTAssertTrue(
            reached,
            (playheadSeconds(in: app) ?? 0) == 0
                ? "The stream never left 00:00 although the player was open for \(Int(playbackTimeout))s: that "
                + "is the simulator's video pipeline wedged, not a stored position — the same build resumes "
                + "correctly after a cold boot of the device"
                : "The stream only reached \(playheadSeconds(in: app).map { "\($0)s" } ?? "no reading") of the "
                + "\(resumeThreshold)s the resume entry needs"
        )
        print("RESUME first pass playhead=\(playheadSeconds(in: app) ?? -1)s")

        // Menu hides the transport bar first and dismisses the player with the next press.
        leavePlayer(in: app)
        // The point of the refresh: the page that was open the whole time has to offer «Продолжить» without
        // being pushed again. A missing button here means the position never reached the store.
        assertDetailTookFocus(in: app)
        XCTAssertTrue(
            element(identifier: "detail.resumeButton", in: app).waitForExistence(timeout: screenTimeout),
            "The detail screen that stayed open after the player offers no «Продолжить»: the position was not "
                + "stored or was not refreshed on the way back"
        )
        print("RESUME offered without relaunching the screen")

        let resumeButton = reopenRelease(labelled: cardLabel, in: app)
        attach(app, named: "detail-resume")
        assertPanelShowsTheResumedEpisode(in: app)

        for step in 0 ..< focusAttempts * returnCycleMultiplier where !isFocused(
            identifier: "detail.resumeButton",
            in: app
        ) {
            XCUIRemote.shared.press(returnCycle[step % returnCycle.count])
            Thread.sleep(forTimeInterval: settleTimeout)
        }

        // «Смотреть» keeps default focus, so the resume action is one press to the left.
        XCTAssertTrue(focus(resumeButton, in: app, pressing: .left), "«Продолжить» cannot be focused with the remote")
        XCUIRemote.shared.press(.select)
        let playerScreen = element(identifier: "player.screen", in: app)
        XCTAssertTrue(
            playerScreen.waitForExistence(timeout: screenTimeout),
            "Selecting «Продолжить» did not open the player"
        )
        Thread.sleep(forTimeInterval: 4)
        attach(app, named: "player-resumed")

        // The system transport bar reports the stream's own playhead: it must continue from where the
        // first pass stopped instead of restarting at 00:00.
        let resumed = revealedPlayhead(in: app)
        XCTAssertNotNil(resumed, "The transport bar does not show the elapsed time after resuming")
        if let resumed {
            print("RESUME resumed playhead=\(resumed)s")
            XCTAssertGreaterThanOrEqual(
                resumed,
                resumeThreshold - 5,
                "Playback restarted at 00:\(resumed) instead of continuing from the saved position"
            )
        }
    }
}
