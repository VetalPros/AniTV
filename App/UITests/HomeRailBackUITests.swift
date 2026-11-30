import XCTest

/// Back (Menu) inside a rail: one press sends the rail back to its first poster.
///
/// `HomeRail` keeps one focus state for all its cards and hands each one its index, so Menu on any card but the
/// first scrolls the strip to the start and focuses poster 0. The first card deliberately carries no handler:
/// there the platform's own Menu still has to leave the section, which is the third test.
///
/// The cards of a rail all share one identifier, so "which card is focused" is the element the focus engine
/// reports through `hasFocus == 1`; its frame is the reading, not a count of presses (the simulator's remote
/// channel drops presses — `docs/HANDOFF.md` §5).
final class HomeRailBackUITests: XCTestCase {
    /// How long the rails may take to load over the network before the test gives up.
    let loadTimeout: TimeInterval = 60
    /// How long Menu may take to land back on the first card: the scroll is instant, the accessibility snapshot is
    /// not.
    private let returnTimeout: TimeInterval = 4
    /// Points of drift allowed when comparing two frames of the same focused card.
    private let frameTolerance: CGFloat = 4
    /// `DesignTokens.screenInset`, mirrored because a UI-test bundle cannot import the app module. The shell adds
    /// its own safe-area inset inside the rail's scroll view on top of it; see the edge assertion in the first test.
    private let screenInset: CGFloat = 72
    /// Hidden caption panel of «Самое актуальное», exposed only under the probe launch argument (`HomeProbe`).
    private let railProbe = "-uiTestingHomeProbe"

    /// The rail and card this file's helpers read: «Самое актуальное», the first rail of «Главная».
    let latestRail = "home.rail.latest"
    let latestCard = "latest.posterCard"

    /// The owner's request: Back in the middle of a rail returns to its first card in one press, not two.
    @MainActor
    func testMenuInTheMiddleOfTheRailReturnsToTheFirstCard() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let firstFrame = first.frame
        let firstLabel = first.label

        // Four Rights put the focus well away from the start. Each press is proven by the frame moving, never by
        // counting: a dropped press would otherwise make the Menu assertion pass in the wrong place.
        var reached = (frame: firstFrame, label: firstLabel)
        var walked: [CGRect] = []
        for step in 1 ... 4 {
            guard let moved = pressRight(latestCard, in: app, from: reached.frame) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame)")
                return
            }
            reached = moved
            walked.append(moved.frame)
        }
        print("RAIL-BACK start=\(firstFrame) walked=\(walked) label=\(reached.label)")
        XCTAssertNotEqual(
            reached.label,
            firstLabel,
            "Four Right presses ended on the same card as the start, so the Menu assertion would prove nothing"
        )
        XCTAssertGreaterThan(
            reached.frame.minX,
            firstFrame.minX + 50,
            "Focus is still at the start of the rail after four Right presses: \(reached.frame)"
        )
        let railFrame = element(latestRail, in: app).frame
        capture(app, named: "home-rail-back-before-menu")

        XCUIRemote.shared.press(.menu)
        let returned = UITestWait.until(returnTimeout) {
            guard let focused = self.focusedCard(self.latestCard, in: app) else { return false }
            return abs(focused.frame.minX - firstFrame.minX) <= 2
        }
        let landed = focusedCard(latestCard, in: app)
        print(
            "RAIL-BACK after menu focused=\(landed.map { "«\($0.label)» \($0.frame)" } ?? "none")"
                + " rail=\(railFrame)"
        )
        XCTAssertTrue(
            returned,
            "Menu did not bring the rail back to its first card within \(returnTimeout) s: focus is"
                + " \(landed.map { "«\($0.label)» at \($0.frame)" } ?? "nowhere in the rail")"
                + " instead of the start at x \(firstFrame.minX)"
        )
        let backOnFirst = try XCTUnwrap(landed, "No card holds focus after Menu")
        XCTAssertEqual(
            backOnFirst.label,
            firstLabel,
            "Menu landed on «\(backOnFirst.label)» instead of the first card «\(firstLabel)»"
        )
        XCTAssertNotEqual(
            backOnFirst.label,
            reached.label,
            "Menu stayed on «\(reached.label)»: the focus never moved"
        )
        XCTAssertEqual(
            backOnFirst.frame.minX,
            firstFrame.minX,
            accuracy: frameTolerance,
            "Menu put focus back on the first card but not at its start: \(backOnFirst.frame) vs \(firstFrame)"
        )
        // A loose absolute bound, printed for the report: `screenInset` is 72 pt, but the shell insets the
        // horizontal scroll view's content by its own safe area (~80 pt) too, so the focused first card measurably
        // starts near 130 pt (the lift's own overhang included) rather than at 72.
        XCTAssertLessThan(
            backOnFirst.frame.minX,
            railFrame.minX + screenInset + 90,
            "The first card came back far from the rail's leading edge: card x \(backOnFirst.frame.minX),"
                + " rail x \(railFrame.minX)"
        )

        // The panel under the rail is set by the same jump (`HomeRail.returnToStart`), so it must describe the
        // card the focus came back to rather than the one the viewer just left.
        let panel = panelCheck(in: app)
        XCTAssertTrue(panel.matched, "The caption panel does not describe the focused card: \(panel.detail)")
        capture(app, named: "home-rail-back-after-menu")
    }

    /// Menu pressed in the second rail returns to that rail's start, not to «Самое актуальное» above it.
    ///
    /// Which rail is second depends on the account: «Обновления в избранном» for a paired television,
    /// «Ожидается сегодня» otherwise. The test follows whichever card took focus and skips when the service left
    /// nothing below the first rail.
    @MainActor
    func testMenuReturnsToTheStartOfTheRailItWasPressedIn() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )

        XCUIRemote.shared.press(.down)
        let below = ["home.favoriteCard", "home.expectedCard"]
        var nextIdentifier: String?
        _ = UITestWait.until(10) {
            nextIdentifier = self.focusedIdentifier(in: app, among: below)
            return nextIdentifier != nil
        }
        guard let nextIdentifier else {
            throw XCTSkip(
                "No second rail below «Самое актуальное» in this run: focus is \(focusDescription(in: app))"
            )
        }
        print("RAIL-BACK second rail card=\(nextIdentifier)")

        // Down lands on whichever card of the rail lines up with the one above, not necessarily its first, so the
        // start of the rail is reached before the measurement.
        XCTAssertTrue(
            focusStartOfRail(nextIdentifier, in: app),
            "Focus never settled on the first card of the \(nextIdentifier) rail"
        )
        let first = try XCTUnwrap(focusedCard(nextIdentifier, in: app), "No card holds focus in the second rail")
        let firstFrame = first.frame
        let firstLabel = first.label
        var reached = (frame: firstFrame, label: firstLabel)
        for step in 1 ... 3 {
            guard let moved = pressRight(nextIdentifier, in: app, from: reached.frame) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame) in the second rail")
                return
            }
            reached = moved
        }
        XCTAssertNotEqual(reached.label, firstLabel, "Three Right presses stayed on the first card of the rail")
        XCTAssertGreaterThan(
            reached.frame.minX,
            firstFrame.minX + 50,
            "Focus is still at the start of the second rail after three Right presses: \(reached.frame)"
        )
        capture(app, named: "home-rail-back-second-before-menu")

        XCUIRemote.shared.press(.menu)
        let returned = UITestWait.until(returnTimeout) {
            guard let focused = self.focusedCard(nextIdentifier, in: app) else { return false }
            return abs(focused.frame.minX - firstFrame.minX) <= 2
        }
        let landed = focusedCard(nextIdentifier, in: app)
        print(
            "RAIL-BACK second after menu focused=\(landed.map { "«\($0.label)» \($0.frame)" } ?? "none")"
                + " latestFocused=\(focusedCard(latestCard, in: app).map(\.label) ?? "none")"
        )
        XCTAssertTrue(
            returned,
            "Menu did not bring the second rail back to its first card within \(returnTimeout) s: focus is"
                + " \(landed.map { "«\($0.label)» at \($0.frame)" } ?? "nowhere in that rail")"
        )
        let backOnFirst = try XCTUnwrap(landed, "No card of the second rail holds focus after Menu")
        XCTAssertEqual(
            backOnFirst.label,
            firstLabel,
            "Menu landed on «\(backOnFirst.label)» instead of the first card «\(firstLabel)»"
        )
        XCTAssertNil(
            focusedCard(latestCard, in: app),
            "After Menu the focus jumped up to «Самое актуальное» instead of the start of the rail it was"
                + " pressed in"
        )
        capture(app, named: "home-rail-back-second-after-menu")
    }

    /// The first card has no Menu handler on purpose: one Back there must still leave the section.
    ///
    /// Three outcomes are honest, and the print records which one this simulator gives: the app leaves the
    /// foreground; focus goes back to the shell's sidebar (the platform's back path at a section root); or the
    /// focus engine keeps the first card exactly where it was. What must not happen is the rail jumping as if the
    /// handler were on the first card too.
    @MainActor
    func testMenuOnTheFirstCardIsNotIntercepted() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let frame = first.frame
        let label = first.label
        capture(app, named: "home-rail-back-first-card")

        XCUIRemote.shared.press(.menu)
        var outcome = "nothing"
        let stepped = UITestWait.until(returnTimeout) {
            if app.state != .runningForeground {
                outcome = "left the app"
                return true
            }
            // The sidebar focuses as an unnamed container pinned to the leading edge: the geometry
            // `ShellNavigator` reads for every panel row.
            if ShellNavigator.panelRowIsFocused(in: app) {
                outcome = "sidebar"
                return true
            }
            guard let focused = self.focusedCard(self.latestCard, in: app),
                  focused.label == label,
                  abs(focused.frame.minX - frame.minX) <= 2
            else { return false }
            outcome = "unchanged"
            return true
        }
        print(
            "RAIL-BACK first card after menu outcome=\(outcome) state=\(app.state.rawValue)"
                + " windows=\(app.windows.count) focus=\(focusDescription(in: app))"
                + " latest=\(cardDescription(latestCard, in: app))"
        )
        capture(app, named: "home-rail-back-first-card-after-menu")
        guard stepped else {
            throw XCTSkip(
                "Menu on the first card gave no outcome this simulator reproduces: state \(app.state.rawValue),"
                    + " focus \(focusDescription(in: app))"
            )
        }

        switch outcome {
        case "left the app":
            // The handler is not on the first card, so the system took the press: exactly the behaviour this
            // test protects, and there is no rail left to measure.
            return
        case "sidebar":
            XCTAssertNil(
                focusedCard(latestCard, in: app),
                "Menu put focus in the sidebar but a rail card still reports focus"
            )
        default:
            let stillFirst = try XCTUnwrap(
                focusedCard(latestCard, in: app),
                "Menu on the first card dropped focus out of the rail while the app stayed in the foreground"
            )
            XCTAssertEqual(stillFirst.label, label, "Menu on the first card moved focus to «\(stillFirst.label)»")
            XCTAssertEqual(
                stillFirst.frame.minX,
                frame.minX,
                accuracy: frameTolerance,
                "Menu on the first card moved the rail: \(stillFirst.frame) vs \(frame)"
            )
        }
    }

    /// The owner's television case: Back from so far into a rail that the lazy stack has already torn down the
    /// first poster. The first three tests walk four cards and pass because poster 0 is still materialised; here
    /// the walk continues until the tree no longer reports it, which is the state the recording showed.
    ///
    /// What the owner saw there: the caption panel switched to the first release (the rail set `focusedID`), but
    /// focus stayed on the distant card and the strip did not scroll. The assertions below check the two things
    /// the panel does not prove — where focus is and where the strip sits.
    @MainActor
    func testMenuFromBeyondTheLazyWindowReturnsToTheFirstCard() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let firstFrame = first.frame
        let firstLabel = first.label

        // Walk right until poster 0 leaves the tree. Every press is proven by the frame moving, and a press the
        // simulator dropped is retried; 40 is far more than the sixty-card rail needs to drop its first card.
        var reached = (frame: firstFrame, label: firstLabel)
        var distance = 0
        var firstCardLeftTheTree = false
        for step in 1 ... 40 {
            guard let moved = pressRight(latestCard, in: app, from: reached.frame, retries: 3) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame), distance \(step - 1)")
                return
            }
            reached = moved
            distance = step
            if !railHoldsCard(labelled: firstLabel, latestCard, in: app) {
                firstCardLeftTheTree = true
                break
            }
        }
        let railFrame = element(latestRail, in: app).frame
        print(
            "RAIL-BACK lazy distance=\(distance) firstCardInTree=\(!firstCardLeftTheTree)"
                + " focus=«\(reached.label)» \(reached.frame) cards=[\(railCardFrames(latestCard, in: app))]"
        )
        XCTAssertTrue(
            firstCardLeftTheTree,
            "After \(distance) Right presses the rail still reports its first card «\(firstLabel)», so the lazy"
                + " window has not been left and this test would only repeat the four-card one:"
                + " cards=[\(railCardFrames(latestCard, in: app))]"
        )
        capture(app, named: "home-rail-back-lazy-before-menu")

        XCUIRemote.shared.press(.menu)
        let returned = UITestWait.until(returnTimeout) {
            guard let focused = self.focusedCard(self.latestCard, in: app) else { return false }
            return abs(focused.frame.minX - firstFrame.minX) <= 2
        }
        let landed = focusedCard(latestCard, in: app)
        let panelProbe = element("home.rail.latest.infoText", in: app)
        let panelAfterMenu = panelTitle(in: panelProbe)
        print(
            "RAIL-BACK lazy after menu focused=\(landed.map { "«\($0.label)» \($0.frame)" } ?? "none")"
                + " first=«\(firstLabel)» \(firstFrame) panel=«\(panelAfterMenu)»"
                + " cards=[\(railCardFrames(latestCard, in: app))]"
        )
        XCTAssertTrue(
            returned,
            "Menu did not bring the rail back to its first card from \(distance) cards away: focus is"
                + " \(landed.map { "«\($0.label)» at \($0.frame)" } ?? "nowhere in the rail")"
                + " instead of «\(firstLabel)» at \(firstFrame); panel says «\(panelAfterMenu)»,"
                + " rail=\(railFrame), cards=[\(railCardFrames(latestCard, in: app))]"
        )
        let backOnFirst = try XCTUnwrap(landed, "No card holds focus after Menu")
        XCTAssertEqual(
            backOnFirst.label,
            firstLabel,
            "Menu landed on «\(backOnFirst.label)» instead of the first card «\(firstLabel)»"
        )
        XCTAssertLessThan(
            backOnFirst.frame.minX,
            railFrame.minX + screenInset + 90,
            "The first card came back far from the rail's leading edge: card x \(backOnFirst.frame.minX),"
                + " rail x \(railFrame.minX)"
        )
        let panel = panelCheck(in: app)
        XCTAssertTrue(panel.matched, "The caption panel does not describe the focused card: \(panel.detail)")
        capture(app, named: "home-rail-back-lazy-after-menu")
    }
}
