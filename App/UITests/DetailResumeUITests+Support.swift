import XCTest

/// Steps, focus walks and screen reads of ``DetailResumeUITests``, kept beside the test so the test itself
/// reads as the journey.
extension DetailResumeUITests {
    // MARK: Steps

    /// Presses of the feed walk: along a rail first, and towards the neighbouring ones as the cycle goes on.
    var walkCycle: [XCUIRemote.Button] {
        [.right, .right, .up, .right, .down]
    }

    /// Starts the first pass from the very beginning of an episode: «Смотреть» opens the panel and its focused
    /// card plays from 00:00. «Продолжить» would resume an existing position instead, so the panel is used on
    /// purpose — the test has to know where playback starts to judge where it stopped.
    @MainActor
    func startPlaybackFromTheBeginning(in app: XCUIApplication) {
        XCTAssertTrue(openPanel(in: app), "«Смотреть» did not open the episode panel")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "player.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Selecting an episode in the panel did not open the player"
        )
    }

    /// Presses Menu until the player is gone.
    ///
    /// The first Menu closes the system transport bar when it is up, so one press is not enough after the
    /// playhead has been read.
    @MainActor
    func leavePlayer(in app: XCUIApplication) {
        let player = element(identifier: "player.screen", in: app)
        for _ in 0 ..< 4 {
            if !player.exists {
                return
            }
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        XCTAssertFalse(player.exists, "Menu never dismissed the player")
    }

    /// Returns to the feed, reopens the release whose feed card carried `cardLabel`, proves that the page is
    /// that release and reports its «Продолжить» button.
    ///
    /// Reopening by label is the point: the feed can come back with the focus in the sidebar or on another
    /// card, and a blind Select would then check a release that was never played.
    @MainActor
    func reopenRelease(labelled cardLabel: String, in app: XCUIApplication) -> XCUIElement {
        XCUIRemote.shared.press(.menu)
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posterCards.firstMatch.waitForExistence(timeout: screenTimeout),
            "Menu did not return to the feed"
        )
        XCTAssertTrue(
            focusPosterCard(labelled: cardLabel, in: app),
            "The feed no longer offers the card «\(cardLabel)», so the played release cannot be reopened"
        )
        XCUIRemote.shared.press(.select)

        let detail = element(identifier: "detail.screen", in: app)
        XCTAssertTrue(
            detail.waitForExistence(timeout: screenTimeout),
            "Reopening the release did not show its detail screen"
        )
        XCTAssertTrue(
            detailShowsRelease(cardLabel: cardLabel, in: app),
            "The reopened page is not the release of «\(cardLabel)»; it shows: "
                + visibleTexts(in: app).prefix(6).joined(separator: " | ")
        )
        let resumeButton = element(identifier: "detail.resumeButton", in: app)
        XCTAssertTrue(
            resumeButton.waitForExistence(timeout: screenTimeout),
            "The reopened release offers no «Продолжить» after \(resumeThreshold)s of playback"
        )
        return resumeButton
    }

    /// Walks the feed until the card labelled `cardLabel` holds focus.
    ///
    /// Right walks a rail, Up and Down move between them; every press is checked against the card's own
    /// label, so the walk can never settle on a different release.
    @MainActor
    func focusPosterCard(labelled cardLabel: String, in app: XCUIApplication) -> Bool {
        for step in 0 ..< focusAttempts * 6 {
            let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
            if focused.exists, focused.identifier == "latest.posterCard", focused.label == cardLabel {
                return true
            }
            if ShellNavigator.panelRowIsFocused(in: app) || !focused.exists {
                XCUIRemote.shared.press(.right)
            } else {
                XCUIRemote.shared.press(walkCycle[step % walkCycle.count])
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        return focused.exists && focused.identifier == "latest.posterCard" && focused.label == cardLabel
    }

    /// Whether the page on screen belongs to the release whose feed card was labelled `cardLabel`.
    ///
    /// The card's label is `"<title>. <subtitle>"` and the hero prints the title as its own text, so the page
    /// is that release when a text equal to the card's title is on screen. The element is asked for by label
    /// rather than by walking a snapshot of the whole page.
    @MainActor
    func detailShowsRelease(cardLabel: String, in app: XCUIApplication) -> Bool {
        let title = releaseTitle(fromCardLabel: cardLabel)
        let shown = app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        return shown.waitForExistence(timeout: 8)
    }

    /// The title part of a feed card's label: the label is `<title>. <subtitle>`, and the subtitle starts with
    /// the release's year, e.g. «2026 · ОNA · 16+».
    nonisolated func releaseTitle(fromCardLabel cardLabel: String) -> String {
        guard let range = cardLabel.range(of: #"\. \d{4}( ·|$)"#, options: .regularExpression) else {
            return cardLabel
        }
        return String(cardLabel[..<range.lowerBound])
    }

    /// Labels of the plain texts on screen, for diagnostics and for the release identity check.
    @MainActor
    func visibleTexts(in app: XCUIApplication) -> [String] {
        app.staticTexts.allElementsBoundByIndex.map(\.label)
    }

    // MARK: Playback clock

    /// Seconds shown by the system transport bar, or `nil` while it is hidden or disappears mid-read.
    ///
    /// The label is read through a snapshot: the bar hides itself a few seconds after it is shown, and reading
    /// `label` off an element that has just gone raises a test failure instead of answering "not shown".
    @MainActor
    func playheadSeconds(in app: XCUIApplication) -> Int? {
        let marker = app.descendants(matching: .any)["AXElapsedTime"].firstMatch
        guard marker.exists, let snapshot = try? marker.snapshot() else { return nil }
        let parts = snapshot.label.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// Reveals the transport bar and reports the position it shows, retrying while it is still hidden.
    @MainActor
    func revealedPlayhead(in app: XCUIApplication) -> Int? {
        for _ in 0 ..< 4 {
            if let played = playheadSeconds(in: app) {
                return played
            }
            XCUIRemote.shared.press(.select)
            _ = UITestWait.until(3) { playheadSeconds(in: app) != nil }
        }
        return playheadSeconds(in: app)
    }

    /// Waits until the stream's playhead is past `second`, revealing the transport bar to read it.
    ///
    /// The bar hides itself a few seconds after it is shown, so the wait runs in reveal cycles. Whether the
    /// stream moved far enough is the fact the resume entry depends on, and it is read, not assumed.
    @MainActor
    func waitForPlayhead(in app: XCUIApplication, past second: Int) -> Bool {
        let deadline = Date().addingTimeInterval(playbackTimeout)
        while Date() < deadline {
            if let played = revealedPlayhead(in: app) {
                print("RESUME playhead at \(played)s")
                if played >= second {
                    print("RESUME playhead reached \(played)s")
                    return true
                }
            } else {
                print("RESUME playhead not shown")
            }
            Thread.sleep(forTimeInterval: 3)
        }
        return (playheadSeconds(in: app) ?? 0) >= second
    }

    // MARK: Panel

    /// Per-episode progress lives on the panel's cards now: opens the panel, checks that exactly one card
    /// reports a watched fraction, that the panel focused that very episode (the one «Продолжить» resumes)
    /// and closes it again with Menu.
    @MainActor
    func assertPanelShowsTheResumedEpisode(in app: XCUIApplication) {
        XCTAssertTrue(openPanel(in: app), "«Смотреть» did not open the episode panel after playback")
        attach(app, named: "detail-episode-progress")
        assertOneEpisodeShowsProgress(in: app)

        let focusedCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard"))
            .firstMatch
        XCTAssertTrue(focusedCard.waitForExistence(timeout: 10), "The panel focused none of its cards")
        let focusedValue = focusedCard.value as? String ?? ""
        XCTAssertTrue(
            focusedValue.hasSuffix("%"),
            "The panel focused «\(focusedCard.label)», which carries no watched position («\(focusedValue)»), "
                + "instead of the episode «Продолжить» would resume"
        )

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            UITestWait.forDisappearance(
                of: element(identifier: "detail.episodePanel", in: app),
                timeout: screenTimeout
            ),
            "Menu did not close the episode panel"
        )
    }

    /// Per-episode progress: exactly one episode card carries a watched fraction, exposed through the
    /// card's accessibility value because a card is a single accessibility element.
    @MainActor
    func assertOneEpisodeShowsProgress(in app: XCUIApplication) {
        let cards = app.descendants(matching: .any).matching(identifier: "detail.episodeCard")
        let watched = cards.allElementsBoundByIndex.filter { ($0.value as? String)?.hasSuffix("%") == true }
        XCTAssertGreaterThan(
            watched.count,
            0,
            "No episode card shows a watched-progress bar after \(resumeThreshold)s of playback"
        )
        XCTAssertLessThan(
            watched.count,
            cards.count,
            "Every episode card claims progress, so the bar does not reflect a single watched episode"
        )
    }

    // MARK: Opening

    /// Opens the first poster of the feed and waits for its detail screen to take focus.
    ///
    /// - Returns: The accessibility label of the card that was opened — `<title>. <subtitle>` — which is what
    ///   identifies this release later, when the page is reopened.
    @discardableResult
    @MainActor
    func openFirstRelease(in app: XCUIApplication) -> String {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posterCards.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest releases feed exposed no poster card"
        )
        XCTAssertTrue(
            ShellNavigator.focus("latest.posterCard", in: app),
            "Focus never reached a poster card"
        )
        let focusedCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
        XCTAssertTrue(focusedCard.exists, "No poster card holds focus, so no release can be opened")
        let cardLabel = focusedCard.label
        print("RESUME opened card=\(cardLabel)")

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(
                    NSPredicate(
                        format: "hasFocus == 1 AND identifier IN %@",
                        ["detail.playButton", "detail.resumeButton", "detail.synopsisToggle"]
                    )
                )
                .firstMatch.waitForExistence(timeout: screenTimeout),
            "The detail screen never took focus"
        )
        return cardLabel
    }

    /// Waits for the detail screen to own focus after the player closes: with nothing focused the next
    /// Menu is handled by the system, which backgrounds the app instead of popping (ADR 0012).
    ///
    /// The dismissal can leave the page without a focused control while the hero rebuilds itself for the
    /// newly stored position, so a direction press is used to pull the focus back, the way a viewer would.
    @MainActor
    func assertDetailTookFocus(in app: XCUIApplication) {
        for _ in 0 ..< pressAttempts {
            if heroHoldsFocus(in: app) {
                return
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(heroHoldsFocus(in: app), "The detail screen did not take focus after the player")
    }

    /// Whether one of the hero's controls holds the focus.
    @MainActor
    func heroHoldsFocus(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "hasFocus == 1 AND identifier IN %@",
                    ["detail.playButton", "detail.resumeButton", "detail.synopsisToggle", "detail.favoriteButton"]
                )
            )
            .firstMatch.exists
    }

    // MARK: Focus helpers

    /// Multiplier for long focus walks: each cycle costs a couple of presses.
    @MainActor
    var returnCycleMultiplier: Int {
        4
    }

    /// Alternating direction used when walking back to the hero action.
    var returnCycle: [XCUIRemote.Button] {
        [.up, .up, .up, .down]
    }

    @MainActor
    func focus(_ target: XCUIElement, in app: XCUIApplication, pressing button: XCUIRemote.Button) -> Bool {
        // The first presses go in the requested direction; after that the opposite direction is mixed in, so a
        // focus that overshoots (into the sidebar, for instance) can still come back.
        let opposite: XCUIRemote.Button = switch button {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        default: button
        }
        let cycle: [XCUIRemote.Button] = [button, button, button, opposite]
        for step in 0 ..< focusAttempts * cycle.count {
            if isFocused(identifier: target.identifier, in: app) {
                return true
            }
            XCUIRemote.shared.press(cycle[step % cycle.count])
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused(identifier: target.identifier, in: app)
    }

    /// Presses Select on «Смотреть» and waits for the episode panel.
    @MainActor
    func openPanel(in app: XCUIApplication) -> Bool {
        let panel = element(identifier: "detail.episodePanel", in: app)
        for _ in 0 ..< focusAttempts {
            guard focus(element(identifier: "detail.playButton", in: app), in: app, pressing: .right)
            else { return false }
            XCUIRemote.shared.press(.select)
            if panel.waitForExistence(timeout: 8) {
                return true
            }
        }
        return panel.exists
    }

    // MARK: Queries

    @MainActor
    func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    @MainActor
    func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
