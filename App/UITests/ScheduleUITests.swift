import XCTest

/// Proves «Расписание»: the sidebar row opens the week's rails, a schedule card opens the release detail with
/// Back returning to the week, and the arrow tile at the end of «Ожидается сегодня» lands on the same section.
///
/// The week itself is thin and uneven — Thursday had a single entry when the endpoint was verified — so the tests
/// assert what must exist (a weekday header, a card, the screen) rather than a count, and they skip rather than
/// fail when the service legitimately has nothing to draw.
final class ScheduleUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let scheduleCardIdentifier = "schedule.posterCard"
    private let openScheduleTileIdentifier = "home.openScheduleTile"

    /// «Расписание» is a sidebar row of its own, between «Каталог» and «Настройки» (ADR 0028).
    @MainActor
    func testSidebarOpensTheWeek() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Главная» never came up, so the walk into the panel proves nothing"
        )
        XCTAssertTrue(
            ShellNavigator.open(.schedule, in: app, timeout: loadTimeout),
            "The sidebar never reached «Расписание»"
        )

        XCTAssertTrue(
            dayHeaders(in: app).firstMatch.waitForExistence(timeout: loadTimeout),
            "«Расписание» showed no weekday header"
        )
        XCTAssertGreaterThan(dayHeaders(in: app).count, 0, "«Расписание» drew no weekday rail at all")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: scheduleCardIdentifier).firstMatch
                .waitForExistence(timeout: loadTimeout),
            "The week's rails hold no cards"
        )
        attach(app, named: "schedule-week")
    }

    /// A card on a weekday rail pushes the release detail on the section's own stack; Menu comes back to the week.
    @MainActor
    func testScheduleCardOpensTheReleaseAndMenuComesBack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "schedule")
        app.launchForTesting()

        let card = app.descendants(matching: .any).matching(identifier: scheduleCardIdentifier).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: loadTimeout), "The week never loaded a card")

        XCTAssertTrue(focusScheduleCard(in: app), "Focus never reached a card of «Расписание»")
        XCUIRemote.shared.press(.select)

        let detail = app.descendants(matching: .any)["detail.screen"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: loadTimeout), "A schedule card did not open the release detail")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(UITestWait.forDisappearance(of: detail, timeout: 20), "Menu did not leave the release detail")
        XCTAssertTrue(
            app.descendants(matching: .any)["schedule.screen"].firstMatch.exists,
            "Back from the release did not return to «Расписание»"
        )
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: scheduleCardIdentifier).firstMatch.exists,
            "The week came back without its rails"
        )
        attach(app, named: "schedule-back-from-release")
    }

    /// The arrow tile closes «Ожидается сегодня» and opens the very same section the sidebar row does. The rail
    /// hides itself when the service expects nothing else today, and that is by design — the test skips then.
    @MainActor
    func testExpectedTodayTileOpensTheWeek() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Главная» never came up"
        )
        let expectedRail = app.descendants(matching: .any)["home.rail.expected"].firstMatch
        guard expectedRail.waitForExistence(timeout: loadTimeout) else {
            throw XCTSkip("The service expects nothing else today; «Ожидается сегодня» is hidden by design")
        }

        let tile = app.descendants(matching: .any)[openScheduleTileIdentifier].firstMatch
        // The tile ends the rail, and a `LazyHStack` only builds what is near the viewport: the element cannot be
        // waited for from here, only walked to.
        XCTAssertTrue(
            focusExpectedTile(tile, in: app),
            "The remote never reached the arrow tile of «Ожидается сегодня»"
        )
        XCTAssertTrue(tile.exists, "The expected rail has no arrow tile at its end")
        XCTAssertFalse(tile.label.isEmpty, "The arrow tile has no accessibility label to read")
        attach(app, named: "home-expected-arrow-tile")

        XCUIRemote.shared.press(.select)

        XCTAssertTrue(
            app.descendants(matching: .any)["schedule.screen"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The arrow tile did not open «Расписание»"
        )
        XCTAssertTrue(
            dayHeaders(in: app).firstMatch.waitForExistence(timeout: loadTimeout),
            "«Расписание» opened from the tile with no weekday rail"
        )
        attach(app, named: "schedule-from-home-tile")
    }

    // MARK: Helpers

    /// Weekday rail headers, matched by the identifier ``HomeRail`` gives each rail's title.
    @MainActor
    private func dayHeaders(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "schedule.rail.", ".title")
        )
    }

    /// Presses the remote until a schedule card holds focus, without assuming where focus started.
    @MainActor
    private func focusScheduleCard(in app: XCUIApplication) -> Bool {
        for step in 0 ..< 16 {
            if focusedCard(in: app).exists {
                return true
            }
            // Right leaves the panel for the first rail; Down covers a focus already inside the content.
            XCUIRemote.shared.press(step.isMultiple(of: 2) ? .right : .down)
            Thread.sleep(forTimeInterval: 0.45)
        }
        return focusedCard(in: app).exists
    }

    @MainActor
    private func focusedCard(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", scheduleCardIdentifier))
            .firstMatch
    }

    /// Walks down to «Ожидается сегодня» and then right along it: the tile is the rail's last focus stop.
    @MainActor
    private func focusExpectedTile(_ tile: XCUIElement, in app: XCUIApplication) -> Bool {
        func tileHasFocus() -> Bool {
            tile.exists && tile.hasFocus
        }

        // Out of the panel and into the content, then rail by rail down to the third one.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0 ..< 5 {
            if tileHasFocus() {
                return true
            }
            if focusedIdentifier(in: app) == "home.expectedCard" {
                break
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        for _ in 0 ..< 40 {
            if tileHasFocus() {
                return true
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.35)
        }
        return tileHasFocus()
    }

    @MainActor
    private func focusedIdentifier(in app: XCUIApplication) -> String {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1"))
            .firstMatch.identifier
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
