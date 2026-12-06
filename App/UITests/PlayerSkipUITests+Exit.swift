import XCTest

/// The pills live in the app's own layer above the player, so the remote's press reaches them first — including
/// Menu, which no longer passes through AVKit's control container. This suite is the guard on that: with a pill
/// focused, Menu must still leave the player the way it always did.
@MainActor
extension PlayerSkipUITests {
    func testMenuLeavesThePlayerWhileAPillHoldsFocus() throws {
        continueAfterFailure = false
        let app = launch(
            [
                UITestLaunchArguments.resetSettings,
                UITestLaunchArguments.startAtOpening,
                UITestLaunchArguments.pickEpisodeWithOpening,
            ]
                + UITestLaunchArguments.skipCountdown(120)
        )
        openFeedAndPlay(in: app)

        let skip = element(identifier: "player.skipButton", in: app)
        try requirePill(skip, kind: .opening)
        let player = element(identifier: "player.screen", in: app)
        XCTAssertTrue(player.exists, "The player is not on screen")
        XCTAssertTrue(waitForFocus(skip, in: app), "The leading pill never held focus")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            waitForDisappearance(of: player, timeout: screenTimeout),
            "Menu did not leave the player while a pill held focus"
        )
        attach(app, named: "player-menu-left-from-pill")

        // Back to the feed, the way every other suite leaves a release.
        leaveToFeed(in: app)
    }
}
