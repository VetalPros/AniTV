import XCTest

/// End-to-end proof of the episode panel behind «Смотреть»: a Liquid Glass column over the release page, in
/// the same card style the detail screen used to draw, that starts the chosen episode, keeps the focus while
/// it is up and gives it back to «Смотреть» on Menu.
///
/// The chosen episode is checked by its title in the system player's info panel, so nothing here depends on
/// coordinates or on private state.
final class DetailEpisodePanelUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let focusAttempts = 6
    private let settleTimeout: TimeInterval = 1.0

    /// Directory the report can point at. The runner writes into the host file system, which is how the
    /// layout captures already travel out of the simulator.
    private let evidenceDirectory = "/tmp"

    // MARK: Tests

    @MainActor
    func testWatchOpensThePanelWithAFocusedEpisode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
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
        // The card is 500 pt wide (16:9, so 281.25 pt tall) inside the panel's 30 pt padding and the list's
        // 20 pt of lift room; the panel is 600 pt with 28 pt to the screen frame. The focused card is measured
        // on its neighbour: the platform's lift grows the focused frame by about 7 %.
        let restingCardWidth = cards.element(boundBy: 1).frame.width
        let focusedCardWidth = focusedCard.frame.width
        let panelWidth = panel.frame.width
        let panelFrame = panel.frame
        let restingFrame = cards.element(boundBy: 1).frame
        let focusedFrame = focusedCard.frame
        print(
            "EPISODE_PANEL geometry panel=\(panelWidth)x\(panelFrame.height) at x=\(panelFrame.minX) "
                + "y=\(panelFrame.minY) card=\(restingCardWidth) focused=\(focusedCardWidth)"
        )
        print(
            "EPISODE_PANEL frames resting=\(restingFrame) focused=\(focusedFrame) "
                + "hint=\(element(identifier: "detail.episodePanel.hint", in: app).frame)"
        )
        for (index, scroll) in app.scrollViews.allElementsBoundByIndex.enumerated() {
            print("EPISODE_PANEL scroll[\(index)]=\(scroll.frame)")
        }
        XCTAssertEqual(
            restingCardWidth,
            500,
            accuracy: 2,
            "The card is \(restingCardWidth) pt wide instead of the 500 pt the owner asked for"
        )
        XCTAssertEqual(panelWidth, 600, accuracy: 2, "The panel is \(panelWidth) pt wide instead of 600")
        XCTAssertEqual(
            panelFrame.height,
            1024,
            accuracy: 2,
            "The panel is \(panelFrame.height) pt tall instead of filling the screen minus 2 × 28 pt"
        )
        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "episode-panel-focused")
        save(screenshot: XCUIScreen.main.screenshot(), as: "episode-panel-focused")
    }

    @MainActor
    func testMenuClosesThePanelAndReturnsFocusToWatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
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
        app.launch()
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
        app.launch()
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
        let playedEpisode = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", String(expectedTitle.prefix(16)))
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

    // MARK: Queries

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// Label of whatever currently holds focus — cheap, unlike walking every static text.
    @MainActor
    private func focusedLabel(in app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return "unknown" }
        return focused.label
    }

    /// Accessibility identifier of whatever currently holds focus, or `nil` when nothing does.
    @MainActor
    private func focusedIdentifier(in app: XCUIApplication) -> String? {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return nil }
        return focused.identifier
    }

    // MARK: Evidence

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Keeps the frame where the report can point at it: a screen capture on disk next to the test result.
    @MainActor
    private func save(screenshot: XCUIScreenshot, as name: String) {
        let url = URL(fileURLWithPath: evidenceDirectory).appendingPathComponent("anitv-\(name).png")
        do {
            try screenshot.pngRepresentation.write(to: url)
            print("EPISODE_PANEL shot=\(url.path)")
        } catch {
            XCTFail("The panel frame could not be written to \(url.path): \(error)")
        }
    }
}
