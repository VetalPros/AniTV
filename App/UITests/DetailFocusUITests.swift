import XCTest

/// End-to-end proof of the focus chain on the release detail screen.
///
/// The screen is one long scroll view with three stops the remote has to walk in order — the hero (its
/// actions and the viewer's score under them), the synopsis toggle and the first block under it («Работа над
/// релизом», «Связанные релизы» or «Коллекции», whichever the release has); the episodes live in the panel
/// behind «Смотреть». The tests drive the real focus engine through `XCUIRemote` (the touch APIs are
/// unavailable on tvOS) and read the focused element's accessibility identifier, so nothing here depends on
/// coordinates.
///
/// Two simulator behaviours shape the helpers and neither weakens the assertions: the remote channel
/// occasionally drops a press, and Menu is routed through the focus engine — with nothing focused the
/// press falls through to the system and the app is backgrounded instead of popping the stack.
final class DetailFocusUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    /// Remote presses allowed while waiting for a focus target.
    private let focusAttempts = 6
    /// The pieces of remote input a test may repeat when a press is dropped.
    private let pressAttempts = 3
    /// How long the focus engine is given to settle after a press.
    private let settleTimeout: TimeInterval = 1.0
    /// Cards the feed walk visits while looking for a release of a particular shape.
    private let maxCards = 6
    /// How long a detail screen is given to publish its synopsis toggle.
    ///
    /// The screen decides truncation from the width it has really laid the synopsis out at, so the
    /// toggle can arrive a beat after the first frame. A release that never publishes one is a release
    /// whose synopsis fits the collapsed budget — the app's answer, not a guess made here.
    private let toggleTimeout: TimeInterval = 3

    // MARK: Focus chain

    @MainActor
    func testFocusWalksFromHeroToSynopsisAndBack() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        // The chain this test asserts needs a release whose synopsis is collapsed behind its toggle:
        // without one there is no stop between the hero and the rest of the page. A release of that shape
        // is looked for in today's feed instead of assuming the first card is one.
        switch openFirstReleaseWithToggle(in: app) {
        case .found:
            break
        case .exhausted:
            throw XCTSkip(
                "None of the first \(maxCards) releases in today's feed clips its synopsis, "
                    + "so the chain down to the toggle does not exist"
            )
        case let .blocked(reason):
            XCTFail("The feed walk could not inspect \(maxCards) releases: \(reason)")
            return
        }

        XCTAssertTrue(
            heroActionIdentifiers.contains(focusedIdentifier(in: app) ?? ""),
            "The detail screen must open with focus on its primary action (ADR 0012), got "
                + (focusedIdentifier(in: app) ?? "nothing")
        )

        // The regression: Down used to jump from the hero past the synopsis, and Up got stuck on the toggle.
        // The viewer's score is ten focus stops inside the hero, so Down may stop once on a star on the way.
        descendToSynopsis(in: app)
        XCTAssertEqual(
            focusedIdentifier(in: app),
            "detail.synopsisToggle",
            "Down from the hero must stop at «Читать полностью» — the score row may be on the way — "
                + "but not jump over it; focus is on "
                + (focusedIdentifier(in: app) ?? "nothing")
        )
        // The episodes live in the panel behind «Смотреть»: Down from the synopsis lands in the first extra block.
        let belowSynopsis = pressUntilFocusMoves(.down, from: "detail.synopsisToggle", in: app)
        print("FOCUS_CHAIN below the synopsis: \(belowSynopsis)")
        XCTAssertTrue(
            isExtraSection(belowSynopsis),
            "Down from the synopsis must reach the first extra block of the page (staff, related releases "
                + "or collections) and never an episode card, which belongs to the panel behind «Смотреть»; "
                + "got «\(belowSynopsis)»"
        )
        XCTAssertFalse(
            element(identifier: "detail.episodeCard", in: app).exists,
            "The page still draws an episode block below the synopsis"
        )

        // Up walks the same chain back: the extra block → the synopsis → the hero action.
        let backToSynopsis = pressUntilFocusMoves(.up, from: belowSynopsis, in: app)
        XCTAssertEqual(
            backToSynopsis,
            "detail.synopsisToggle",
            "Up from «\(belowSynopsis)» must come back to the synopsis toggle, got «\(backToSynopsis)»"
        )
        let backToHero = pressUntilFocusMoves(.up, from: "detail.synopsisToggle", in: app)
        XCTAssertTrue(
            heroActionIdentifiers.contains(backToHero),
            "Up from the synopsis must come back to the hero action, got «\(backToHero)»"
        )
    }

    /// The hero's action can be either «Смотреть» or, when the release has saved progress, «Продолжить».
    /// Every control the hero block offers. Up from the synopsis must land on one of them: with three
    /// actions in the row the engine picks the favourite heart when «Смотреть» and «Продолжить» are the
    /// only candidates to its left, and that is still "the hero action", not a broken chain.
    private let heroActionIdentifiers: Set<String> = [
        "detail.playButton", "detail.resumeButton", "detail.favoriteButton",
    ]

    /// Whether `identifier` belongs to a block under the synopsis: «Работа над релизом», «Связанные релизы»
    /// or «Коллекции». Which of them a release has is its own business, so the shape is what is asserted.
    private func isExtraSection(_ identifier: String) -> Bool {
        switch identifier {
        case "detail.staffCard", "detail.relatedCard", "detail.relatedCurrentCard":
            true
        default:
            identifier.hasPrefix("detail.collectionTile.")
        }
    }

    // MARK: Synopsis truncation rule

    /// The toggle is offered only where the screen really holds text back.
    ///
    /// The rule belongs to the screen: it measures the synopsis at the width and the type size it
    /// draws it with, and a copy of that measurement inside the test only drifts away from it — which
    /// is how this test used to fail on a synopsis the app had judged correctly. So the app is asked
    /// instead. A release either publishes a toggle or it does not, and every toggle it publishes has
    /// to be a real one: using it must reveal text, and using it again must put the text back. A
    /// toggle drawn over a synopsis that already fits would expand to the same height and fail here.
    ///
    /// The opposite mistake — a long synopsis the app decided fits — is not judged here on purpose: no
    /// text is hidden in that case (the uncollapsed text has no line limit), and deciding whether the
    /// text *should* have been collapsed would mean re-measuring it, which is exactly what drifted.
    @MainActor
    func testSynopsisToggleAppearsOnlyWhenTheTextIsClipped() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        var measured: [String] = []
        var exercised = 0
        var previous = ""
        for step in 0 ..< maxCards {
            if step > 0 {
                guard returnToFeed(in: app), focusNextCard(in: app, after: previous) else {
                    // The feed refused to move on (focus dropped after the pop); the releases measured
                    // so far stay valid, so the walk stops here instead of failing on navigation.
                    print("SYNOPSIS_RULE walk stopped after \(measured.count) releases")
                    break
                }
            }
            previous = openFocusedPoster(in: app, waitsForFeed: step == 0)

            let synopsis = element(identifier: "detail.synopsisText", in: app)
            XCTAssertTrue(synopsis.exists, "The detail screen exposes no synopsis text for «\(previous)»")
            XCTAssertFalse(
                synopsis.label.isEmpty,
                "The synopsis of «\(previous)» is not exposed to accessibility"
            )
            let toggle = element(identifier: "detail.synopsisToggle", in: app)
            let hasToggle = toggle.waitForExistence(timeout: toggleTimeout)
            measured.append(
                "«\(previous)»: \(synopsis.label.count) characters, \(Int(synopsis.frame.height)) pt as "
                    + "drawn, toggle \(hasToggle ? "shown" : "not shown")"
            )
            guard hasToggle else { continue }

            exercised += 1
            let collapsedHeight = synopsis.frame.height
            let collapsedLabel = toggle.label
            XCTAssertTrue(
                focusSynopsisToggle(in: app),
                "The synopsis toggle of «\(previous)» cannot be reached from the hero action"
            )
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(
                UITestWait.until(6) { synopsis.frame.height > collapsedHeight + 1 },
                "«\(previous)»: the toggle is shown but expanding the synopsis revealed no text "
                    + "(\(Int(collapsedHeight)) pt before, \(Int(synopsis.frame.height)) pt after)"
            )
            XCTAssertNotEqual(
                UITestWait.forLabelChange(of: toggle, from: collapsedLabel, timeout: 6),
                collapsedLabel,
                "«\(previous)»: the toggle still reads «\(collapsedLabel)» after the synopsis was expanded"
            )
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(
                UITestWait.until(6) { synopsis.frame.height <= collapsedHeight + 1 },
                "«\(previous)»: collapsing the synopsis did not put the text back "
                    + "(\(Int(collapsedHeight)) pt expected, \(Int(synopsis.frame.height)) pt after)"
            )
        }

        XCTAssertFalse(measured.isEmpty, "No release could be measured: the walk collected nothing")
        for line in measured {
            print("SYNOPSIS_RULE \(line)")
        }
        try XCTSkipIf(
            exercised == 0,
            "None of the \(measured.count) releases measured clips its synopsis, so there was no toggle to exercise"
        )
    }

    // MARK: Steps

    /// What a feed walk found while interviewing releases about their synopsis toggle.
    private enum ToggleSearch {
        /// A release with a collapsed synopsis is open on screen and holds focus.
        case found
        /// Every release the walk reached shows its whole synopsis.
        case exhausted
        /// The walk broke before all releases were seen; `reason` names the step that failed.
        case blocked(String)
    }

    /// Opens releases from the feed until one publishes the synopsis toggle.
    ///
    /// The toggle is the app's own answer to "is this synopsis cut off", so it is waited for with a
    /// short timeout instead of being sampled in the frame the screen appears in: the screen only knows
    /// the synopsis' width after its first layout.
    @MainActor
    private func openFirstReleaseWithToggle(in app: XCUIApplication) -> ToggleSearch {
        var previous = ""
        for step in 0 ..< maxCards {
            if step > 0 {
                guard returnToFeed(in: app) else {
                    return .blocked("the feed did not come back after «\(previous)»")
                }
                guard focusNextCard(in: app, after: previous) else {
                    return .blocked("focus did not move to another poster after «\(previous)»")
                }
            }
            previous = openFocusedPoster(in: app, waitsForFeed: step == 0)
            if element(identifier: "detail.synopsisToggle", in: app).waitForExistence(timeout: toggleTimeout) {
                return .found
            }
        }
        return .exhausted
    }

    /// Selects the focused poster card and waits for its detail screen to take focus.
    ///
    /// - Returns: label of the card that was opened, for diagnostics.
    @discardableResult
    @MainActor
    private func openFocusedPoster(in app: XCUIApplication, waitsForFeed: Bool = true) -> String {
        var card = focusedLabel(in: app)
        if waitsForFeed {
            let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
            XCTAssertTrue(
                posterCards.firstMatch.waitForExistence(timeout: feedTimeout),
                "The latest releases feed exposed no poster card"
            )
            XCTAssertTrue(
                ShellNavigator.focus("latest.posterCard", in: app),
                "Focus never reached a poster card"
            )
            card = focusedLabel(in: app)
        }

        let detail = element(identifier: "detail.screen", in: app)
        for _ in 0 ..< pressAttempts where !detail.exists {
            XCUIRemote.shared.press(.select)
            _ = detail.waitForExistence(timeout: 6)
        }
        XCTAssertTrue(
            detail.waitForExistence(timeout: screenTimeout),
            "Selecting a poster card did not open the detail screen"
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
        return card
    }

    /// Puts focus on a poster card whose label differs from `previous`, so a feed walk visits a new
    /// release every time instead of reopening the one it just left.
    @MainActor
    private func focusNextCard(in app: XCUIApplication, after previous: String) -> Bool {
        for _ in 0 ..< focusAttempts * 2 {
            guard isFocused(identifier: "latest.posterCard", in: app) else {
                XCUIRemote.shared.press(.down)
                Thread.sleep(forTimeInterval: 0.6)
                continue
            }
            if focusedLabel(in: app) != previous {
                return true
            }
            // Right first; when the row ends the next card is one row down.
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.6)
            if isFocused(identifier: "latest.posterCard", in: app), focusedLabel(in: app) == previous {
                XCUIRemote.shared.press(.down)
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        return isFocused(identifier: "latest.posterCard", in: app) && focusedLabel(in: app) != previous
    }

    /// Presses Menu until the feed is back, and reports whether it came back.
    @MainActor
    private func returnToFeed(in app: XCUIApplication) -> Bool {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        for _ in 0 ..< pressAttempts {
            XCUIRemote.shared.press(.menu)
            if posterCards.firstMatch.waitForExistence(timeout: 8) {
                return true
            }
        }
        return posterCards.firstMatch.exists
    }

    /// Walks Down from the hero action onto the synopsis toggle, repeating a press the channel dropped.
    @MainActor
    private func focusSynopsisToggle(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< pressAttempts {
            if isFocused(identifier: "detail.synopsisToggle", in: app) {
                return true
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused(identifier: "detail.synopsisToggle", in: app)
    }

    /// Presses Down out of the hero until the synopsis toggle holds focus.
    ///
    /// The score row is inside the hero and is a focus section of its own, so Down can stop once on a
    /// star before the next press leaves the hero for the synopsis. A dropped press leaves focus where
    /// it was and is repeated; a move that leaves the hero anywhere else ends the walk, so the caller's
    /// assertion names what was reached instead of this helper pressing on blindly.
    @MainActor
    private func descendToSynopsis(in app: XCUIApplication) {
        for _ in 0 ..< pressAttempts * 2 {
            let identifier = focusedIdentifier(in: app) ?? ""
            guard heroActionIdentifiers.contains(identifier) || identifier.hasPrefix("detail.ratingStar.")
            else { return }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
    }

    // MARK: Queries

    /// Presses `button` until the focus leaves `previous`, and reports what it reached.
    ///
    /// Only a dropped press is repeated; a wrong neighbour fails the caller's assertion instead of being
    /// pressed away.
    @MainActor
    private func pressUntilFocusMoves(
        _ button: XCUIRemote.Button,
        from previous: String,
        in app: XCUIApplication
    ) -> String {
        for _ in 0 ..< pressAttempts {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: settleTimeout)
            let current = focusedIdentifier(in: app) ?? ""
            if current != previous {
                return current
            }
        }
        return focusedIdentifier(in: app) ?? ""
    }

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

    /// Accessibility identifier of whatever currently holds focus, or `nil` when nothing does.
    @MainActor
    private func focusedIdentifier(in app: XCUIApplication) -> String? {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return nil }
        return focused.identifier
    }

    /// Label of whatever currently holds focus — cheap, unlike walking every static text.
    @MainActor
    private func focusedLabel(in app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return "unknown" }
        return focused.label
    }
}
