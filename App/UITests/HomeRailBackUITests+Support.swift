import XCTest

/// Reading, steering and captures for `HomeRailBackUITests`, kept out of the test class so the class body stays
/// readable — the same split `PlayerEpisodeNavigationUITests` uses for its probe helpers.
///
/// Focus is read, never counted. The simulator's remote channel drops presses (`docs/HANDOFF.md` §5), so every
/// helper waits for the accessibility snapshot to show the frame it expects before the next press.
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
            let leftmost = cards.element(boundBy: 0)
            // A rail scrolled far to the right may not have built its first card yet; then it is simply not the
            // reference and one more Left is pressed.
            if leftmost.exists, abs(focusedX - leftmost.frame.minX) <= 2 {
                return true
            }
            XCUIRemote.shared.press(.left)
            _ = UITestWait.until(3) {
                guard let now = self.focusedCard(identifier, in: app) else { return false }
                return abs(now.frame.minX - focusedX) > 1
            }
        }
        guard let focused = focusedCard(identifier, in: app) else { return false }
        return abs(focused.frame.minX - cards.element(boundBy: 0).frame.minX) <= 2
    }

    /// Right, proven by the focused card's frame moving: a dropped press must not look like a step.
    ///
    /// - Returns: The card that holds focus afterwards, or `nil` when the press moved nothing.
    func pressRight(
        _ identifier: String,
        in app: XCUIApplication,
        from previous: CGRect
    ) -> (frame: CGRect, label: String)? {
        XCUIRemote.shared.press(.right)
        let moved = UITestWait.until(5) {
            guard let focused = self.focusedCard(identifier, in: app) else { return false }
            return focused.frame.minX > previous.minX + 1
        }
        guard moved, let focused = focusedCard(identifier, in: app) else { return nil }
        // Read into values at once: `focusedCard` is a live query and would resolve to whatever holds focus
        // later, which is exactly the card the Menu assertion compares against.
        return (focused.frame, focused.label)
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
        app.launch()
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
