import XCTest

/// Proves the shape of «Главная»: a rail of fresh releases, and a favourites rail that exists only for a
/// signed-in viewer (ADR 0031).
final class HomeUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    /// Launch argument that exposes the rail probes (`HomeProbe.argument`): how many cards the endless rail
    /// holds and what its caption panel says.
    private let homeProbe = "-uiTestingHomeProbe"
    /// Releases per catalogue page; the endless rail's first page.
    private let firstPageSize = 20

    @MainActor
    func testLatestRailShowsReleaseCards() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        let rail = app.descendants(matching: .any)["home.rail.latest"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The «Самое актуальное» rail never appeared")

        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            cards.firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail shows no cards"
        )
        XCTAssertGreaterThan(cards.count, 1, "A rail should offer more than one release to walk through")
    }

    /// The freshness caption is gone from the UI, and the hidden probe that replaced it exists only under the
    /// UI-test launch argument — a production launch must not carry the element at all.
    @MainActor
    func testFreshnessProbeIsAbsentWithoutTheLaunchArgument() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["latest.updatedAt"].firstMatch.exists,
            "A production launch exposed the hidden freshness probe"
        )
    }

    /// The favourites rail is whatever the account is: present with cards when signed in, absent when not.
    ///
    /// The account state comes from the panel header, which is the only place that knows it (ADR 0032);
    /// travelling through the profile cover to learn it would make this test depend on the cover too.
    @MainActor
    func testFavouritesRailFollowsTheAccount() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        guard let signedIn = ShellNavigator.accountSignedIn(in: app) else {
            XCTFail("The account header never reported whether this TV is paired")
            return
        }
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» was not reachable after reading the header")

        let favouritesRail = app.descendants(matching: .any)["home.rail.favorites"].firstMatch
        if signedIn {
            XCTAssertTrue(
                favouritesRail.waitForExistence(timeout: loadTimeout),
                "A signed-in viewer got no «Обновления в избранном» rail"
            )
            let cards = app.descendants(matching: .any).matching(identifier: "home.favoriteCard")
            XCTAssertTrue(cards.firstMatch.exists, "The favourites rail is on screen but empty")
            attach(app, named: "home-signed-in")
        } else {
            XCTAssertFalse(favouritesRail.exists, "A signed-out viewer got a favourites rail")
        }
    }

    @MainActor
    func testFavouritesRailIsAbsentWhenSignedOut() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.signedOut]
        app.launchForTesting()

        // The fresh rail has to be there, otherwise the assertion below would pass for the wrong reason.
        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared, so the missing favourites rail proves nothing"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["home.rail.favorites"].firstMatch.exists,
            "A signed-out viewer got a favourites rail"
        )
    }

    /// The owner's report: leaving «Главная» and coming back showed «Загружаем новинки…» for a second or two,
    /// because `TabView` unloaded the section and its `@State` view models refetched from scratch. The rails
    /// and their models now live above the tabs, so the return paints what was already loaded.
    @MainActor
    func testReturningFromCatalogPaintsTheRailsWithoutTheSpinner() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        let rail = app.descendants(matching: .any)["home.rail.latest"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The «Самое актуальное» rail never appeared")

        XCTAssertTrue(ShellNavigator.open(.catalog, in: app), "The sidebar never reached «Каталог»")
        XCTAssertTrue(
            UITestWait.forDisappearance(of: rail, timeout: 5),
            "«Главная» stayed on screen while «Каталог» was selected, so the return proves nothing"
        )

        // The navigator's usual settle is skipped: the assertion is about how fast the return paints.
        XCTAssertTrue(ShellNavigator.select(.home, in: app, settle: 0.2), "The sidebar never reached «Главная»")
        XCTAssertTrue(
            rail.waitForExistence(timeout: 1.5),
            "Returning to «Главная» did not paint the rail within 1.5 s: the section was refetching from scratch"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["home.loading"].firstMatch.exists,
            "Returning to «Главная» showed the loading state although the rails were already loaded"
        )
    }

    /// «Ожидается сегодня» is the third rail, below «Обновления в избранном» (the owner's order). The
    /// service may legitimately have nothing left to publish today, in which case the rail is hidden by
    /// design and this run skips instead of failing.
    @MainActor
    func testExpectedTodayRailSitsBelowTheFavouritesRail() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        guard let signedIn = ShellNavigator.accountSignedIn(in: app) else {
            XCTFail("The account header never reported whether this TV is paired")
            return
        }
        guard signedIn else {
            throw XCTSkip("A signed-out viewer has no favourites rail to order the schedule against")
        }
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» was not reachable after reading the header")

        let favourites = app.descendants(matching: .any)["home.rail.favorites"].firstMatch
        XCTAssertTrue(
            favourites.waitForExistence(timeout: loadTimeout),
            "A signed-in viewer got no «Обновления в избранном» rail"
        )
        let expected = app.descendants(matching: .any)["home.rail.expected"].firstMatch
        guard expected.waitForExistence(timeout: 30) else {
            throw XCTSkip("The service expects nothing else today; the rail is hidden by design")
        }
        XCTAssertGreaterThan(
            expected.frame.minY,
            favourites.frame.minY,
            "«Ожидается сегодня» is not below «Обновления в избранном»"
        )
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "home.expectedCard").firstMatch.exists,
            "The expected rail is on screen but holds no cards"
        )
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Endless rail and caption panel

    /// «Самое актуальное» is endless: walking right far enough must append older releases, and the focus engine
    /// must keep moving afterwards.
    ///
    /// That second half is the real assertion. `LazyHStack` inside a `ScrollView` with `scrollClipDisabled`
    /// plus appended pages is the exact combination ADR 0015 documents as silently killing remote navigation:
    /// the scroll view reports all content as visible and the focus engine stops scrolling. The counter alone
    /// would still pass in that failure mode, so the test also proves that a later Right press moves focus.
    @MainActor
    func testLatestRailKeepsPagingAndFocusKeepsMoving() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [homeProbe]
        app.launchForTesting()

        let rail = app.descendants(matching: .any)["home.rail.latest"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The «Самое актуальное» rail never appeared")

        let counter = app.descendants(matching: .any)["home.latest.loadedCount"].firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: loadTimeout), "The rail exposes no loaded-card counter")
        XCTAssertEqual(
            counter.value as? String,
            String(firstPageSize),
            "The rail should start with exactly one catalogue page"
        )
        XCTAssertTrue(focusLatestCard(in: app), "Focus never reached a card of «Самое актуальное»")

        // The model asks for the next page when focus is five cards from the end, so the counter passes 20
        // before the remote has run out of cards to walk.
        var loaded = loadedCount(in: counter)
        for _ in 0 ..< 30 where loaded <= firstPageSize {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
            loaded = loadedCount(in: counter)
        }
        XCTAssertGreaterThan(
            loaded,
            firstPageSize,
            "Walking right never loaded a second page: the rail stopped at \(loaded) cards"
        )
        XCTAssertTrue(rail.exists, "The rail disappeared while it was paging")

        // The regression ADR 0015 warns about: paging must not leave the focus engine with nowhere to go.
        let before = focusedCard(in: app).label
        var moved = false
        for _ in 0 ..< 5 where !moved {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.45)
            let focused = focusedCard(in: app)
            moved = focused.exists && focused.label != before
        }
        XCTAssertTrue(
            moved,
            "Focus stopped moving after the rail appended a page: lazy content plus scrollClipDisabled"
                + " swallowed the remote (ADR 0015)"
        )
        attach(app, named: "home-endless-rail")
    }

    /// One caption panel follows the rail's focus: moving to the second card must replace the title line.
    @MainActor
    func testRailInfoPanelFollowsFocus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [homeProbe]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        let panel = app.descendants(matching: .any)["home.rail.latest.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The rail exposes no caption panel")
        XCTAssertTrue(focusLatestCard(in: app), "Focus never reached a card of «Самое актуальное»")

        // Let the panel's 400 ms detail dwell settle, so the value read here is the panel of the focused card
        // rather than a half-filled first render.
        Thread.sleep(forTimeInterval: 2)
        let firstTitle = panelTitle(in: panel)
        XCTAssertFalse(firstTitle.isEmpty, "The caption panel starts with an empty title")

        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertGreaterThan(cards.count, 1, "A rail with one card cannot prove the panel follows focus")

        XCUIRemote.shared.press(.right)
        let changed = UITestWait.until(5) { panelTitle(in: panel) != firstTitle }
        let secondTitle = panelTitle(in: panel)
        XCTAssertTrue(changed, "The caption panel still says «\(firstTitle)» after focus moved")
        // The panel follows the focus state immediately; the accessibility snapshot that reports `hasFocus`
        // catches up a beat later, so the card is waited for instead of read once.
        let focusFollowed = UITestWait.until(5) { focusedCard(in: app).label.hasPrefix(secondTitle) }
        XCTAssertTrue(
            focusFollowed,
            "The panel shows «\(secondTitle)» while the focused card is «\(focusedCard(in: app).label)»"
        )
        attach(app, named: "home-caption-panel")
    }

    /// The caption panel names the release's main genre, never the comma-joined list the owner saw. The test
    /// cannot read the API, so it proves the shape instead of the name: every metadata piece except the rating
    /// (whose decimal comma is the locale's) and the freshness phrase (which joins its relative time to the
    /// clock) must be comma-free. A list joined with `", "` fails this, a single genre name does not.
    @MainActor
    func testRailInfoPanelNamesOneGenreOnly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [homeProbe]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        let panel = app.descendants(matching: .any)["home.rail.latest.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The rail exposes no caption panel")
        XCTAssertTrue(focusLatestCard(in: app), "Focus never reached a card of «Самое актуальное»")

        // Let the panel's 400 ms detail dwell settle before reading its text.
        Thread.sleep(forTimeInterval: 2)
        let pieces = panelMetadata(in: panel)
        XCTAssertGreaterThan(pieces.count, 1, "The caption panel has a title but no metadata to inspect")

        let commaSeparated = pieces.filter { piece in
            !piece.hasPrefix("★") && !carriesClock(piece) && piece.contains(",")
        }
        XCTAssertTrue(
            commaSeparated.isEmpty,
            "The caption panel prints a comma-joined genre list: \(commaSeparated)"
                + " in «\((panel.value as? String) ?? "")»"
        )
        attach(app, named: "home-caption-one-genre")
    }

    /// Presses the remote until a «Самое актуальное» card holds focus, without assuming where focus started.
    @MainActor
    private func focusLatestCard(in app: XCUIApplication) -> Bool {
        for step in 0 ..< 16 {
            if focusedCard(in: app).exists {
                return true
            }
            // Right leaves the sidebar for the rail; Down covers a focus already inside the section.
            XCUIRemote.shared.press(step.isMultiple(of: 2) ? .right : .down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return focusedCard(in: app).exists
    }

    @MainActor
    private func focusedCard(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
    }

    @MainActor
    private func loadedCount(in probe: XCUIElement) -> Int {
        Int((probe.value as? String) ?? "") ?? 0
    }

    /// The title line of the panel probe; the probe reports `"title | metadata"`.
    @MainActor
    private func panelTitle(in probe: XCUIElement) -> String {
        ((probe.value as? String) ?? "").components(separatedBy: " | ").first ?? ""
    }

    /// The metadata pieces of the panel probe, split the way ``RailInfoPanel`` joins them.
    @MainActor
    private func panelMetadata(in probe: XCUIElement) -> [String] {
        let value = (probe.value as? String) ?? ""
        guard let separator = value.range(of: " | ") else { return [] }
        return value[separator.upperBound...].components(separatedBy: " · ")
    }

    /// Whether a metadata piece carries the freshness clock (`19:59`), which legitimately holds a comma after
    /// its relative phrase in both app languages.
    private func carriesClock(_ piece: String) -> Bool {
        piece.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) != nil
    }
}
