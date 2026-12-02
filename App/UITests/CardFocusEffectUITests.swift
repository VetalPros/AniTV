import XCTest

/// The poster card's focus treatment: the platform's lift on the artwork, the caption outside it.
///
/// One pass over the shipped behaviour: focus the first card of «Самое актуальное», keep the frame, prove the
/// remote still walks the rail and scrolls it, and prove the card's accessibility element still covers the
/// caption. The last check is the regression this test exists for — with the effect on the artwork subtree the
/// element's frame used to collapse to the poster alone, which would break VoiceOver on every card.
final class CardFocusEffectUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    /// Long enough for the platform's lift to settle before the frame is read.
    private let settle: TimeInterval = 1.2

    @MainActor
    func testFocusedCardKeepsItsCaptionAndNavigation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.resetSettings]
        app.launchForTesting()

        let rail = app.descendants(matching: .any)["home.rail.latest"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The «Новинки» rail never appeared")
        XCTAssertTrue(focusFirstCard(in: app), "Focus never settled on the first poster card")
        Thread.sleep(forTimeInterval: settle)

        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        let focused = try XCTUnwrap(focusedCard(in: app), "No poster card holds focus")
        print("CARD-FOCUS focused frame \(focused.frame)")
        XCTAssertFalse(focused.label.isEmpty, "The card lost its accessibility label")
        XCTAssertTrue(focused.label.contains("."), "The label is not the «title. subtitle» pair: \(focused.label)")
        capture(app, named: "card-focus")

        // The caption has to be inside the element. The poster alone is 2:3, so a frame that stops at the
        // artwork is shorter than the unfocused card beside it, which carries no effect at all.
        let neighbour = cards.element(boundBy: 1)
        XCTAssertTrue(neighbour.exists, "The rail has no second card to compare with")
        print("CARD-FOCUS neighbour frame \(neighbour.frame)")
        XCTAssertGreaterThanOrEqual(
            focused.frame.height,
            neighbour.frame.height - 20,
            "The focused card's accessibility frame no longer covers the caption"
        )

        assertNavigationStillWorks(in: app)
    }

    // MARK: Focus

    /// Puts focus on the leftmost card, so the frame is always the same tile.
    @MainActor
    private func focusFirstCard(in app: XCUIApplication) -> Bool {
        guard ShellNavigator.focus("latest.posterCard", in: app) else { return false }
        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        for _ in 0 ..< 10 {
            guard let focused = focusedCard(in: app) else { return false }
            if abs(focused.frame.minX - cards.element(boundBy: 0).frame.minX) < 2 {
                return true
            }
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return false
    }

    @MainActor
    private func focusedCard(in app: XCUIApplication) -> XCUIElement? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
        return element.exists ? element : nil
    }

    // MARK: Navigation

    /// Right must move focus to the next card and keep moving until the rail scrolls; Down must leave the
    /// rail for the favourites rail when there is one below it.
    @MainActor
    private func assertNavigationStillWorks(in app: XCUIApplication) {
        guard let firstFocused = focusedCard(in: app) else {
            XCTFail("No poster card holds focus before the navigation check")
            return
        }
        let startX = firstFocused.frame.minX
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 0.8)
        guard let secondFocused = focusedCard(in: app) else {
            XCTFail("Right dropped focus off the rail")
            return
        }
        XCTAssertGreaterThan(
            secondFocused.frame.minX,
            startX + 1,
            "Right did not move focus to the next card"
        )

        // The rail scrolls when focus reaches the edge: the focused tile then stops advancing to the right
        // while the content moves under it. Fourteen releases are in the feed, so nine presses cannot run
        // out of cards and pass this for the wrong reason.
        var previousX = secondFocused.frame.minX
        var scrolled = false
        for _ in 0 ..< 8 {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.6)
            guard let focused = focusedCard(in: app) else { break }
            if focused.frame.minX <= previousX + 1 {
                scrolled = true
                break
            }
            previousX = focused.frame.minX
        }
        XCTAssertTrue(scrolled, "The rail never scrolled while focus walked right")

        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.8)
        let favourites = app.descendants(matching: .any)["home.rail.favorites"].firstMatch
        if favourites.exists {
            let favouriteFocused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "home.favoriteCard"))
                .firstMatch
            XCTAssertTrue(favouriteFocused.exists, "Down never left «Новинки» for the favourites rail")
        } else {
            // A signed-out viewer has nothing below the first rail, so the only promise is that the focus
            // engine does not lose focus altogether.
            let anyFocused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1"))
                .firstMatch
            XCTAssertTrue(anyFocused.exists, "Down dropped focus entirely")
        }
    }

    // MARK: Capture

    /// Keeps the frame in the test report and writes the PNG the owner is shown.
    @MainActor
    private func capture(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        write(screenshot, named: name)
    }

    @MainActor
    private func write(_ screenshot: XCUIScreenshot, named name: String) {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
