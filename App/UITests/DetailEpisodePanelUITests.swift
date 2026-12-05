import XCTest

/// End-to-end proof of the episode panel behind «Смотреть»: a Liquid Glass column over the release page, in
/// the same card style the detail screen used to draw, that starts the chosen episode, keeps the focus while
/// it is up and gives it back to «Смотреть» on Menu.
///
/// The chosen episode is checked by its title in the system player's info panel, so nothing here depends on
/// coordinates or on private state.
final class DetailEpisodePanelUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30
    let focusAttempts = 6
    let settleTimeout: TimeInterval = 1.0

    /// Directory the report can point at. The runner writes into the host file system, which is how the
    /// layout captures already travel out of the simulator.
    let evidenceDirectory = "/tmp"

    // MARK: Tests

    @MainActor
    func testWatchOpensThePanelWithAFocusedEpisode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)

        XCUIRemote.shared.press(.select)
        let panel = element(identifier: "detail.episodePanel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: screenTimeout), "«Смотреть» did not open the episode panel")
        attach(app, named: "episode-panel")
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-panel")

        // The panel draws the release's episodes in one column, with no heading of its own.
        let cards = app.descendants(matching: .any).matching(identifier: "detail.episodeCard")
        XCTAssertGreaterThan(cards.count, 0, "The episode panel rendered no episodes")
        XCTAssertFalse(
            element(identifier: "detail.episodePanel.count", in: app).exists,
            "The panel still draws its «Серии» heading"
        )
        print("EPISODE_PANEL cards=\(cards.count)")

        // A card owns focus as soon as the panel is up, so Select is never a wasted press.
        let focusedCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard"))
            .firstMatch
        XCTAssertTrue(
            focusedCard.waitForExistence(timeout: 10),
            "The episode panel never focused one of its cards"
        )
        // The card is 440 pt wide (16:9, so 247.5 pt tall) inside the panel's 30 pt padding and the list's
        // 20 pt of lift room; the panel is 540 pt with 28 pt to the screen frame. The focused card is measured
        // on its neighbour: the platform's lift grows the focused frame by about 7 %.
        // The focused card is measured on a neighbour at rest: the platform's lift grows the focused frame.
        let restingCards = cards.allElementsBoundByIndex.filter { !$0.hasFocus }
        XCTAssertGreaterThanOrEqual(restingCards.count, 2, "The panel has fewer than two cards at rest")
        let restingCardWidth = restingCards[0].frame.width
        let focusedCardWidth = focusedCard.frame.width
        let panelWidth = panel.frame.width
        // SwiftUI reports the container of a scrolling list with the list's own overflow on tvOS (the scroll
        // view itself answers 538 × 1080 for a 540 × 1024 panel), so the panel is proven through the card it
        // holds: 440 pt wide at x = 1402 means 28 + 30 + 20 pt of margin on the leading side and 540 pt of glass.
        let restingFrame = restingCards[0].frame
        let focusedFrame = focusedCard.frame
        print(
            "EPISODE_PANEL geometry panel(ax)=\(panelWidth)x\(panel.frame.height) at x=\(panel.frame.minX) "
                + "card=\(restingCardWidth) focused=\(focusedCardWidth)"
        )
        print("EPISODE_PANEL frames resting=\(restingFrame) focused=\(focusedFrame)")
        XCTAssertFalse(
            element(identifier: "detail.episodePanel.hint", in: app).exists,
            "The panel still draws the remote hint line"
        )
        for (index, scroll) in app.scrollViews.allElementsBoundByIndex.enumerated() {
            print("EPISODE_PANEL scroll[\(index)]=\(scroll.frame)")
        }
        XCTAssertEqual(
            restingCardWidth,
            440,
            accuracy: 2,
            "The card is \(restingCardWidth) pt wide instead of the 440 pt the owner asked for"
        )
        XCTAssertEqual(
            restingFrame.minX,
            1402,
            accuracy: 2,
            "The card starts at \(restingFrame.minX) pt: the panel is not 540 pt wide with 28 pt to the frame"
        )
        XCTAssertEqual(
            restingFrame.height,
            247.5,
            accuracy: 2,
            "The card is \(restingFrame.height) pt tall instead of 16:9 at 440 pt wide"
        )
        assertCardRhythm(cards: cards, restingCards: restingCards)
        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "episode-panel-focused")
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-panel-focused")
    }

    /// The same card with and without focus, for the question about the shadow under it.
    ///
    /// Nothing is asserted here: the frames are the evidence, compared pixel by pixel outside the test.
    @MainActor
    func testCaptureFocusedAndRestingCard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        Thread.sleep(forTimeInterval: 1.5)
        // Second card focused.
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.5)
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-card-second-focused")
        // First card focused again, so the second one is at rest.
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 1.5)
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-card-second-resting")
    }

    /// Scrolling must not paint anything outside the panel's glass.
    ///
    /// The list is a scroll view, and on tvOS a scroll view does not clip what it scrolls: without the panel's
    /// own clip the cards travelled over the top edge and were drawn on the page behind it. The proof is a
    /// pixel comparison of two frames — above the panel the strip has to stay identical, while the same
    /// comparison inside the list has to change, which is the control showing the check can see movement.
    @MainActor
    func testScrolledListStaysInsideThePanel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)
        XCUIRemote.shared.press(.select)
        let panel = element(identifier: "detail.episodePanel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: screenTimeout), "«Смотреть» did not open the episode panel")
        // The lift of the first card has to settle before the baseline is taken.
        Thread.sleep(forTimeInterval: 1.5)
        let before = XCUIScreen.main.screenshot()

        for _ in 0 ..< 5 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        Thread.sleep(forTimeInterval: 1.5)
        let after = XCUIScreen.main.screenshot()
        attach(app, named: "episode-panel-scrolled")
        save(screenshot: after, as: "episode-panel-scrolled")

        // Above the glass: the panel starts 28 pt from the frame (see ``EpisodePanelMetrics``), so the strip
        // from the top of the screen to 22 pt belongs to the page and nothing else.
        let outside = CGRect(x: 1360, y: 0, width: 520, height: 22)
        // Inside the list, over the artwork of the first cards: this strip has to change when the list scrolls.
        let inside = CGRect(x: 1410, y: 120, width: 420, height: 120)
        let leak = difference(before, after, in: outside)
        let control = difference(before, after, in: inside)
        print("EPISODE_PANEL clip outside=\(leak.map { String(format: "%.2f", $0) } ?? "no image") "
            + "inside=\(control.map { String(format: "%.2f", $0) } ?? "no image")")

        guard let leak, let control else {
            XCTFail("The frames could not be compared")
            return
        }
        XCTAssertGreaterThan(control, 4, "The list did not scroll, so the clipping check proves nothing")
        XCTAssertLessThan(leak, 1, "Content was drawn above the panel's glass while the list scrolled")
    }

    @MainActor
    func testMenuClosesThePanelAndReturnsFocusToWatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)

        XCUIRemote.shared.press(.select)
        let panel = element(identifier: "detail.episodePanel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: screenTimeout), "«Смотреть» did not open the episode panel")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            UITestWait.forDisappearance(of: panel, timeout: screenTimeout),
            "Menu did not close the episode panel"
        )
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Closing the panel did not leave the detail page in place"
        )
        XCTAssertFalse(
            element(identifier: "player.screen", in: app).exists,
            "Closing the panel with Menu started playback anyway"
        )
        // The remote has to land on «Смотреть» again: with the focus dropped, the next Menu backgrounds the
        // app instead of popping the screen.
        XCTAssertTrue(
            UITestWait.until(10) { isFocused(identifier: "detail.playButton", in: app) },
            "Focus did not return to «Смотреть» after the panel closed"
        )
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-panel-closed")
    }

    @MainActor
    func testFocusStaysInsideTheOpenPanel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        XCTAssertTrue(isFocused(identifier: "detail.episodeCard", in: app), "The panel opened with no focused card")

        // One column, no horizontal neighbours: Left and Right must not hand the remote back to the page or
        // to the sidebar while the panel is up.
        for button in [XCUIRemote.Button.left, .right, .left, .right] {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
            print("EPISODE_PANEL \(button) -> \(focusedIdentifier(in: app) ?? "nothing")")
            XCTAssertTrue(
                isFocused(identifier: "detail.episodeCard", in: app),
                "A \(button) press took focus out of the open panel"
            )
            XCTAssertFalse(
                ShellNavigator.panelRowIsFocused(in: app),
                "A \(button) press focused the sidebar while the episode panel was open"
            )
        }

        // Down walks the column and stays in it.
        let beforeDown = focusedLabel(in: app)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertTrue(
            isFocused(identifier: "detail.episodeCard", in: app),
            "Down left the episode column"
        )
        print("EPISODE_PANEL down: \(beforeDown) -> \(focusedLabel(in: app))")
        // …and it really walks the list rather than swallowing the press.
        XCTAssertNotEqual(
            focusedLabel(in: app),
            beforeDown,
            "Down did not move to the next episode of the column"
        )

        // The column scrolls under the focus: the last episode is reachable with Down alone, and its card is
        // never clipped by the panel's edge.
        let allCards = app.descendants(matching: .any).matching(identifier: "detail.episodeCard")
        let lastLabel = allCards.allElementsBoundByIndex.last?.label ?? "none"
        for _ in 0 ..< allCards.count + 4 where focusedLabel(in: app) != lastLabel {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(
            focusedLabel(in: app),
            lastLabel,
            "Down never scrolled the column to the last episode"
        )
        attach(app, named: "episode-panel-last")
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-panel-last")
    }

    @MainActor
    func testSelectingAnEpisodeInThePanelStartsIt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)
        focusPlayButton(in: app)

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        let focusedCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard"))
            .firstMatch
        XCTAssertTrue(
            focusedCard.waitForExistence(timeout: 10),
            "The episode panel never focused one of its cards"
        )
        // The card label is "<title>, <ordinal>"; the player repeats only the title.
        let expectedTitle = focusedCard.label
            .components(separatedBy: ", ")
            .dropLast()
            .joined(separator: ", ")

        XCUIRemote.shared.press(.select)
        let player = element(identifier: "player.screen", in: app)
        XCTAssertTrue(
            player.waitForExistence(timeout: screenTimeout),
            "Selecting an episode in the panel did not open the player"
        )
        attach(app, named: "player-picked-episode")

        // The system player's info panel repeats the episode it is playing, which is the only honest way
        // to tell "this episode" from "some episode" from the outside. The element is asked for by label
        // instead of enumerating the whole screen: the info panel is still filling in as the stream starts,
        // and a walk over a snapshot taken a moment earlier can lose an element under it.
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        // The caption reads «2026 • 1 эпизод · <title>» since the info sheet started carrying the release
        // (ADR 0065), so the title is inside the label rather than at its start.
        let playedEpisode = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", String(expectedTitle.prefix(16)))
        ).firstMatch
        XCTAssertTrue(
            playedEpisode.waitForExistence(timeout: screenTimeout),
            "The player does not show the episode that was picked in the panel («\(expectedTitle)»)"
        )
    }

    // MARK: Steps

    /// Opens the first poster of the feed and waits for its detail screen to take focus.
    @MainActor
    private func openFirstRelease(in app: XCUIApplication) {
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
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "hasFocus == 1 AND identifier IN %@",
                    ["detail.playButton", "detail.resumeButton", "detail.synopsisToggle"]
                )
            ).firstMatch.waitForExistence(timeout: screenTimeout),
            "The detail screen never took focus"
        )
    }

    /// Puts focus on «Смотреть»: when «Продолжить» is present it sits to the left of it and takes the
    /// focus first, so one Right press is enough.
    @MainActor
    private func focusPlayButton(in app: XCUIApplication) {
        for _ in 0 ..< focusAttempts {
            if isFocused(identifier: "detail.playButton", in: app) {
                return
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        XCTAssertTrue(isFocused(identifier: "detail.playButton", in: app), "«Смотреть» cannot be focused")
    }
}
