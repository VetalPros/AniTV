import XCTest

/// Reading, steering and captures for `HomeRailBackUITests`, kept out of the test class so the class body stays
/// readable — the same split `PlayerEpisodeNavigationUITests` uses for its probe helpers.
///
/// Focus is read, never counted. The simulator's remote channel drops presses (`docs/HANDOFF.md` §5), so every
/// helper waits for the accessibility snapshot to show the frame it expects before the next press.
/// Where a rightward walk through a rail ended, and whether it left the rail's first card on screen.
struct RailWalk {
    /// The card holding focus afterwards, read into values.
    let reached: (frame: CGRect, label: String)
    /// How many Right presses actually moved focus.
    let distance: Int
    /// Whether the first card still overlaps the rail: a short rail can be at its far end yet show it.
    let firstStillOnScreen: Bool
}

@MainActor
extension HomeRailBackUITests {
    // MARK: Focus

    /// Puts focus on the leftmost card of `identifier`'s rail, waiting for the focus engine between presses.
    ///
    /// Focus can start in the sidebar, on another card of the same rail, or (for the second test) on a rail above,
    /// so the helper alternates Right and Down first and then walks Left until the focused card sits where the
    /// rail's first card does.
    func focusStartOfRail(_ identifier: String, in app: XCUIApplication) -> Bool {
        for step in 0 ..< 16 where focusedCard(identifier, in: app) == nil {
            // Right leaves the sidebar and walks the rail; Down reaches a rail below the one focus is in.
            XCUIRemote.shared.press(step.isMultiple(of: 2) ? .right : .down)
            _ = UITestWait.until(3) { self.focusedCard(identifier, in: app) != nil }
        }
        guard focusedCard(identifier, in: app) != nil else { return false }

        let cards = app.descendants(matching: .any).matching(identifier: identifier)
        for _ in 0 ..< 40 {
            guard let focused = focusedCard(identifier, in: app) else { return false }
            let focusedX = focused.frame.minX
            // A rail scrolled far to the right may not have built its first card yet; then it is simply not the
            // reference and one more Left is pressed. The leftmost card is found by geometry, not by the query
            // order: the accessibility tree reports a `LazyHStack`'s cards in creation order, which is not the
            // order they sit in.
            let leftmostX = cards.allElementsBoundByIndex.map(\.frame.minX).min()
            if let leftmostX, abs(focusedX - leftmostX) <= 2 {
                return true
            }
            XCUIRemote.shared.press(.left)
            _ = UITestWait.until(3) {
                guard let now = self.focusedCard(identifier, in: app) else { return false }
                return abs(now.frame.minX - focusedX) > 1
            }
        }
        guard let focused = focusedCard(identifier, in: app) else { return false }
        let leftmostX = cards.allElementsBoundByIndex.map(\.frame.minX).min()
        return leftmostX.map { abs(focused.frame.minX - $0) <= 2 } ?? false
    }

    /// Right, proven by the focused card changing: a dropped press must not look like a step.
    ///
    /// The simulator's remote channel drops presses, so a press that moves nothing is retried up to `retries`
    /// times before it is reported as a loss.
    ///
    /// Near the end of the loaded page the strip scrolls the next card into view and that card's screen x can be
    /// **smaller** than the previous one's, so the label is the primary evidence and the frame is the fallback
    /// for a rail whose cards share a title.
    ///
    /// - Returns: The card that holds focus afterwards, or `nil` when every press moved nothing.
    func pressRight(
        _ identifier: String,
        in app: XCUIApplication,
        from previous: CGRect,
        previousLabel: String? = nil,
        retries: Int = 1
    ) -> (frame: CGRect, label: String)? {
        for _ in 0 ..< max(1, retries) {
            XCUIRemote.shared.press(.right)
            let moved = UITestWait.until(5) {
                guard let focused = self.focusedCard(identifier, in: app) else { return false }
                if let previousLabel, focused.label != previousLabel {
                    return true
                }
                return abs(focused.frame.minX - previous.minX) > 1
            }
            guard moved, let focused = focusedCard(identifier, in: app) else { continue }
            // Read into values at once: `focusedCard` is a live query and would resolve to whatever holds focus
            // later, which is exactly the card the Menu assertion compares against.
            return (focused.frame, focused.label)
        }
        return nil
    }

    /// Walks right until the card labelled `firstLabel` no longer overlaps the rail, or `maxSteps` is reached.
    ///
    /// Distance alone proves nothing: a rail whose first card is still on screen can already be at its start. The
    /// reading is the first card's own frame against the rail's box, which is what the owner saw move away.
    ///
    /// - Returns: Where focus ended and whether the walk left the first card on screen.
    func walkPastFirstCard(
        _ identifier: String,
        first: (frame: CGRect, label: String),
        rail: CGRect,
        in app: XCUIApplication,
        maxSteps: Int
    ) -> RailWalk {
        var reached = first
        var distance = 0
        var stillOnScreen = true
        for step in 1 ... maxSteps {
            guard let moved = pressRight(
                identifier,
                in: app,
                from: reached.frame,
                previousLabel: reached.label,
                retries: 3
            ) else {
                print("RAIL-BACK walk \(identifier) stopped at step \(step): no press moved focus")
                break
            }
            reached = moved
            distance = step
            stillOnScreen = railCard(labelled: first.label, identifier, in: app).map { card in
                card.frame.maxX > rail.minX + 1 && card.frame.minX < rail.maxX - 1
            } ?? false
            if !stillOnScreen {
                break
            }
        }

        return RailWalk(reached: reached, distance: distance, firstStillOnScreen: stillOnScreen)
    }

    /// The rail's card carrying `label`, or `nil` when the lazy stack has torn it down.
    func railCard(labelled label: String, _ identifier: String, in app: XCUIApplication) -> XCUIElement? {
        let element = app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
        return element.exists ? element : nil
    }

    /// One Menu press must restore both the strip and the focus of `identifier`'s rail to its first card.
    ///
    /// The two halves are asserted separately on purpose: the owner's defects were a strip that did not move and
    /// a focus that landed on the nearest *visible* card, and either of them alone satisfies neither half.
    ///
    /// - Parameters:
    ///   - first: The first card's frame and label, read before the walk.
    ///   - railIdentifier: The rail element, for the frames printed in the failure message.
    func assertMenuReturnsToStart(
        _ identifier: String,
        railIdentifier: String,
        in app: XCUIApplication,
        first: (frame: CGRect, label: String),
        panelProbe: String? = nil
    ) {
        let before = railCardFrames(identifier, in: app)
        XCUIRemote.shared.press(.menu)
        let returned = UITestWait.until(returnTimeout) {
            guard let focused = self.focusedCard(identifier, in: app) else { return false }
            return focused.label == first.label && abs(focused.frame.minX - first.frame.minX) <= 2
        }
        let landed = focusedCard(identifier, in: app)
        let panel = panelProbe.map { panelTitle(in: element($0, in: app)) } ?? "no probe"
        print(
            "RAIL-BACK \(identifier) after menu focused="
                + (landed.map { "«\($0.label)» \($0.frame)" } ?? "none")
                + " first=«\(first.label)» \(first.frame) panel=«\(panel)»"
                + " rail=\(element(railIdentifier, in: app).frame)"
                + " before=[\(before)] cards=[\(railCardFrames(identifier, in: app))]"
        )
        XCTAssertTrue(
            returned,
            "Menu did not bring \(identifier) back to its first card: focus is"
                + " \(landed.map { "«\($0.label)» at \($0.frame)" } ?? "nowhere in that rail")"
                + " instead of «\(first.label)» at \(first.frame); panel says «\(panel)»,"
                + " rail=\(element(railIdentifier, in: app).frame), cards=[\(railCardFrames(identifier, in: app))]"
        )
        guard let backOnFirst = landed else { return }
        XCTAssertEqual(
            backOnFirst.label,
            first.label,
            "Menu landed on «\(backOnFirst.label)» instead of the first card «\(first.label)»"
        )
        XCTAssertEqual(
            backOnFirst.frame.minX,
            first.frame.minX,
            accuracy: frameTolerance,
            "Menu put focus back on the first card but the strip did not scroll there:"
                + " \(backOnFirst.frame) vs \(first.frame)"
        )
    }

    /// Whether the rail still reports a card carrying `label` at all.
    ///
    /// A `LazyHStack` tears down the views it scrolled far away from, and that is exactly the state the owner's
    /// television showed when Back failed: the first poster was no longer in the accessibility tree, so the
    /// focus state could name a view that did not exist. A count is not enough here — the label identifies the
    /// poster, and the rail's cards all share one identifier.
    func railHoldsCard(labelled label: String, _ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch.exists
    }

    /// The frames of every card of `identifier`'s rail the accessibility tree currently holds, as
    /// `"«label» x"` lines: evidence for how wide the lazy stack's window is at that moment.
    ///
    /// The tree changes while a rail scrolls, and an indexed read of a card that has just been torn down is a
    /// hard XCUITest failure rather than an empty read, so every index is checked before it is used.
    func railCardFrames(_ identifier: String, in app: XCUIApplication) -> String {
        let cards = app.descendants(matching: .any).matching(identifier: identifier)
        var lines: [String] = []
        for index in 0 ..< min(cards.count, 40) {
            let card = cards.element(boundBy: index)
            guard card.exists else { continue }
            lines.append("«\(card.label)» \(Int(card.frame.minX))")
        }
        return lines.joined(separator: ", ")
    }

    /// The card of `identifier`'s rail that currently holds focus, or `nil` when focus is elsewhere.
    func focusedCard(_ identifier: String, in app: XCUIApplication) -> XCUIElement? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch
        return element.exists ? element : nil
    }

    /// Which of `identifiers` holds focus right now, or `nil` when none of them does.
    func focusedIdentifier(in app: XCUIApplication, among identifiers: [String]) -> String? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier IN %@", identifiers))
            .firstMatch
        return element.exists ? element.identifier : nil
    }

    // MARK: Launch and reading

    func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launchForTesting()
        return app
    }

    /// The rail and at least one card of it are on screen.
    func waitForLatestRail(in app: XCUIApplication) -> Bool {
        guard element(latestRail, in: app).waitForExistence(timeout: loadTimeout) else { return false }
        return element(latestCard, in: app).waitForExistence(timeout: loadTimeout)
    }

    /// Whether the caption panel under «Самое актуальное» names the card that holds focus, and what it said.
    func panelCheck(in app: XCUIApplication) -> (matched: Bool, detail: String) {
        let panel = element("home.rail.latest.infoText", in: app)
        guard panel.waitForExistence(timeout: 10) else { return (false, "the rail exposes no caption panel") }
        let matched = UITestWait.until(6) {
            guard let focused = self.focusedCard(self.latestCard, in: app) else { return false }
            let title = self.panelTitle(in: panel)
            return !title.isEmpty && focused.label.hasPrefix(title)
        }
        if matched {
            return (true, "")
        }
        return (
            false,
            "panel says «\(panelTitle(in: panel))», focus is \(cardDescription(latestCard, in: app))"
        )
    }

    func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The title line of the panel probe; the probe reports `"title | metadata"`.
    func panelTitle(in probe: XCUIElement) -> String {
        ((probe.value as? String) ?? "").components(separatedBy: " | ").first ?? ""
    }

    /// What holds focus anywhere in the app, for a failure message: identifier (or "unnamed"), label and frame.
    func focusDescription(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard element.exists else { return "nowhere" }
        let identifier = element.identifier.isEmpty ? "unnamed" : element.identifier
        return "\(identifier) «\(element.label)» \(element.frame)"
    }

    func cardDescription(_ identifier: String, in app: XCUIApplication) -> String {
        focusedCard(identifier, in: app).map { "«\($0.label)» \($0.frame)" } ?? "none"
    }

    // MARK: Capture

    /// Keeps the frame in the test report so a failure can be read against the picture.
    func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
