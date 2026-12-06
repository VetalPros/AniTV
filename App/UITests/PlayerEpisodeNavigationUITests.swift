import XCTest

/// The two things the owner asked the player for after using it on the Apple TV: previous/next episode as
/// transport-bar controls, and autoplay of the next episode when the current one ends.
///
/// Both features are proven against the episode the *player* reports, not against a button that exists. The app
/// exposes that reading through `PlayerEpisodeProbe` (`-uiTestingPlayerProbe`), the same invisible-element
/// shape `RefreshProbe` uses. Reaching the end of a real episode would take the whole episode, so these tests
/// start the real stream a few seconds before its real end and let it play out: the end event, the HLS item and
/// the switch are all real, only the way there is shortened.
final class PlayerEpisodeNavigationUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30
    let focusAttempts = 10
    let settleTimeout: TimeInterval = 0.8
    /// How long the real end of the stream is given to arrive after a start a few seconds before it.
    let endTimeout: TimeInterval = 150

    // MARK: Transport-bar controls

    @MainActor
    func testTransportBarNextAndPreviousSwitchTheEpisodeInsideThePlayer() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, UITestLaunchArguments.pickEpisodeWithNeighbors]
            + [UITestLaunchArguments.playerProbe])
        try openFeedAndPlay(in: app, needing: .neighbours)

        let player = element(identifier: "player.screen", in: app)
        let start = try requireProbe(in: app)
        XCTAssertGreaterThanOrEqual(start.episode, 2, "The test needs an episode with episodes on both sides")

        let next = transportItem(nextLabels, in: app)
        let previous = transportItem(previousLabels, in: app)
        revealTransportBar(in: app)
        XCTAssertTrue(
            next.waitForExistence(timeout: screenTimeout),
            "The transport bar has no next-episode control: \(app.debugDescription)"
        )
        XCTAssertTrue(previous.exists, "The transport bar has no previous-episode control")
        attach(app, named: "player-transport-previous-next")

        XCTAssertTrue(focus(next, in: app), "The remote never reached the next-episode control")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            try waitForEpisode(start.episode + 1, in: app, timeout: screenTimeout),
            start.episode + 1,
            "Pressing next did not start the following episode"
        )
        XCTAssertTrue(player.exists, "Switching episodes dismissed the player")
        let afterNext = try requireProbe(in: app)
        XCTAssertNotEqual(
            afterNext.title,
            start.title,
            "The player still reports the old episode's title, so the transport bar cannot follow it"
        )

        // The bar is captured open here: the system draws its title and subtitle from the new item's metadata,
        // which `switchTo` rebuilt for the episode that is now playing.
        revealTransportBar(in: app)
        XCTAssertTrue(transportBarIsUp(in: app), "The transport bar did not open after switching episodes")
        attach(app, named: "player-transport-next-episode")

        XCTAssertTrue(focus(previous, in: app), "The remote never reached the previous-episode control")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            try waitForEpisode(start.episode, in: app, timeout: screenTimeout),
            start.episode,
            "Pressing previous did not return to the episode that was playing before"
        )

        // One more step back reaches the first episode, where a previous episode does not exist.
        revealTransportBar(in: app)
        XCTAssertTrue(focus(previous, in: app), "The remote never reached the previous-episode control again")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            try waitForEpisode(1, in: app, timeout: screenTimeout),
            1,
            "Pressing previous on the second episode did not reach the first one"
        )
        revealTransportBar(in: app)
        XCTAssertTrue(transportBarIsUp(in: app), "The transport bar did not open on the first episode")
        XCTAssertTrue(
            UITestWait.until(screenTimeout) { !previous.exists },
            "The first episode still offers a previous-episode control"
        )
        XCTAssertTrue(next.exists, "The first episode lost its next-episode control")
        attach(app, named: "player-transport-first-episode")
    }

    /// The next episode starts the way the first one did: the picture, and no transport bar over it.
    ///
    /// The owner asked for both starts to be clean, and this is the check that they are: the bar is opened by a
    /// press, the viewer takes the transport-bar control to the next episode, and the bar is gone again.
    @MainActor
    func testNextEpisodeStartsWithoutTheTransportBar() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, UITestLaunchArguments.pickEpisodeWithNeighbors]
            + [UITestLaunchArguments.playerProbe])
        try openFeedAndPlay(in: app, needing: .neighbours)

        let start = try requireProbe(in: app)
        XCTAssertFalse(transportBarIsUp(in: app), "The player opened with its transport bar on screen")
        revealTransportBar(in: app)
        XCTAssertTrue(transportBarIsUp(in: app), "The first press did not open the transport bar")
        attach(app, named: "player-transport-before-next")

        let next = transportItem(nextLabels, in: app)
        XCTAssertTrue(next.waitForExistence(timeout: screenTimeout), "The bar has no next-episode control")
        XCTAssertTrue(focus(next, in: app), "The remote never reached the next-episode control")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            try waitForEpisode(start.episode + 1, in: app, timeout: screenTimeout),
            start.episode + 1,
            "Pressing next did not start the following episode"
        )

        XCTAssertTrue(
            UITestWait.until(6) { !self.transportBarIsUp(in: app) },
            "The next episode started with the transport bar of the previous one still on screen"
        )
        attach(app, named: "player-transport-next-episode-clean")
    }

    // MARK: Autoplay

    @MainActor
    func testAutoplayStartsTheNextEpisodeWhenEnabled() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.pickEpisodeWithShortEnding,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.startNearEnd(8)
        )
        try openFeedAndPlay(in: app, needing: .following)

        let start = try requireProbe(in: app)
        let player = element(identifier: "player.screen", in: app)
        XCTAssertEqual(
            try waitForEpisode(start.episode + 1, in: app, timeout: endTimeout),
            start.episode + 1,
            "Autoplay did not start the next episode at the end"
        )
        XCTAssertTrue(player.exists, "Autoplay dismissed the player")
        attach(app, named: "player-autoplay-next-episode")
    }

    @MainActor
    func testAutoplayOffStopsAtTheEndOfTheEpisode() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.pickEpisodeWithShortEnding,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.startNearEnd(8)
        )
        XCTAssertTrue(
            setSwitch(identifier: "settings.autoplay", on: false, in: app),
            "Could not turn autoplay off"
        )
        try openFeedAndPlay(in: app, needing: .following)

        let start = try requireProbe(in: app)
        XCTAssertTrue(
            waitForEnd(in: app, timeout: endTimeout),
            "The stream never reported its end, so the test cannot tell what autoplay did"
        )
        // Past the end event: nothing may start by itself.
        Thread.sleep(forTimeInterval: 6)
        let after = try requireProbe(in: app)
        XCTAssertEqual(after.episode, start.episode, "Autoplay started an episode although it is off")
        XCTAssertTrue(after.ended, "The player left the end of the episode")
        XCTAssertTrue(element(identifier: "player.screen", in: app).exists, "The player went away at the end")
        attach(app, named: "player-autoplay-off-at-the-end")
    }

    @MainActor
    func testLastEpisodeEndsWithoutStartingAnything() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.pickLastEpisode,
                UITestLaunchArguments.playerProbe,
            ]
                + UITestLaunchArguments.startNearEnd(8)
        )
        try openFeedAndPlay(in: app, needing: .previous)

        let start = try requireProbe(in: app)

        // The bar must not offer a next episode the release does not have. Read before the stream ends: at the
        // end AVKit replaces the bar with its own end-of-playback panel, and custom entries are not drawn there.
        revealTransportBar(in: app)
        XCTAssertTrue(transportBarIsUp(in: app), "The transport bar did not open on the last episode")
        XCTAssertTrue(
            UITestWait.until(screenTimeout) { transportItem(previousLabels, in: app).exists },
            "The last episode lost its previous-episode control"
        )
        XCTAssertFalse(
            transportItem(nextLabels, in: app).exists,
            "The last episode offers a next-episode control although nothing follows it"
        )
        attach(app, named: "player-transport-last-episode")

        XCTAssertTrue(waitForEnd(in: app, timeout: endTimeout), "The last episode never reported its end")
        Thread.sleep(forTimeInterval: 6)
        let after = try requireProbe(in: app)
        XCTAssertEqual(after.episode, start.episode, "The last episode started something after its end")
        XCTAssertTrue(after.ended, "The player left the end of the last episode")
        XCTAssertTrue(element(identifier: "player.screen", in: app).exists, "The player went away at the end")
        XCTAssertFalse(
            element(identifier: "player.failed.title", in: app).exists,
            "The end of the last episode was reported as a playback failure"
        )
        attach(app, named: "player-last-episode-ended")
    }
}
