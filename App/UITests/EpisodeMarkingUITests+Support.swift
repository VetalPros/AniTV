import XCTest

/// The journey both episode-marking tests share: a poster on the feed, its release screen, and the episode panel
/// behind «Смотреть». Kept beside the tests so the tests themselves read as what the viewer does.
///
/// The walk is the same one `DetailEpisodePanelUITests` uses, repeated here because its helpers are private to
/// that suite and the two are deliberately independent: this suite must fail on its own if the panel's journey
/// changes, not because a neighbour's helper was edited.
@MainActor
extension EpisodeMarkingUITests {
    // MARK: Steps

    /// Opens the first poster of the feed and waits for its release screen to take focus.
    func openFirstRelease(in app: XCUIApplication) {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posterCards.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest releases feed exposed no poster card"
        )
        XCTAssertTrue(
            ShellNavigator.focus("latest.posterCard", in: app),
            "Focus never reached a poster card"
        )

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element("detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the release screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "hasFocus == 1 AND identifier IN %@",
                    ["detail.playButton", "detail.resumeButton", "detail.synopsisToggle"]
                )
            ).firstMatch.waitForExistence(timeout: screenTimeout),
            "The release screen never took focus"
        )
        focusPlayButton(in: app)
    }

    /// Puts focus on «Смотреть»: when «Продолжить» is present it sits to the left and takes focus first, so one
    /// Right press is enough.
    func focusPlayButton(in app: XCUIApplication) {
        for _ in 0 ..< 6 {
            if isFocused("detail.playButton", in: app) {
                return
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(isFocused("detail.playButton", in: app), "«Смотреть» cannot be focused")
    }

    /// Opens the episode panel and waits for one of its cards to hold the remote.
    func openEpisodePanel(in app: XCUIApplication) {
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element("detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        _ = focusedEpisodeCard(in: app).waitForExistence(timeout: 10)
    }

    // MARK: Queries

    func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// The panel card that owns focus: the one ▶❚❚ acts on.
    func focusedEpisodeCard(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard"))
            .firstMatch
    }

    /// Whether the panel is still over the release page.
    func panelStillOpen(in app: XCUIApplication) -> Bool {
        element("detail.episodePanel", in: app).exists
    }
}
