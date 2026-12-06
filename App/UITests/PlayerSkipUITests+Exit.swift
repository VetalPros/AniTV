import XCTest

/// The pill lives in the player's own content overlay, and Menu must still leave the player the way it always
/// did while the pill holds focus. This suite is the guard on that.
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
        // No walk back to the feed here: the test has proved what it set out to prove, and the next test
        // relaunches the app anyway.
    }
}
