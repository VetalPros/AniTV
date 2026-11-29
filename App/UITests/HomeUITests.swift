import XCTest

/// Proves the shape of «Главная»: a rail of fresh releases, and a favourites rail that exists only for a
/// signed-in viewer (ADR 0031).
final class HomeUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60

    @MainActor
    func testLatestRailShowsReleaseCards() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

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
        app.launch()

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
        app.launch()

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
        app.launch()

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
        app.launch()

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
        app.launch()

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
}
