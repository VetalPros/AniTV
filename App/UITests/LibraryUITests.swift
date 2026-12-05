import XCTest

/// Proves the two states of «Медиатека» that the owner asked for: a signed-out TV sees the local
/// «Продолжить просмотр» history and nothing else, and a paired one sees the account rails beside it.
///
/// The history fixtures are written by the app itself under `-uiTestingSeedProgress` (``LibraryProgressSeed``):
/// four records over three releases whose releases exist on the service, so the rail's alias lookups resolve
/// and the cards carry a deterministic progress bar. One of them mixes a pause with a finished next episode.
/// The account half is honest about the simulator: a TV without a session, or an account with no favourites
/// and no collection, has nothing to check and the test skips instead of asserting a state it invented.
final class LibraryUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    /// Waiting for the account rails is a network round trip per rail; the first launch of a simulator is slow.
    private let accountTimeout: TimeInterval = 45

    private let screenIdentifier = "library.screen"
    private let continueRailIdentifier = "library.rail.continue"
    private let continueCardIdentifier = "library.continueCard"
    private let favoritesRailIdentifier = "library.rail.favorites"
    private let emptyIdentifier = "library.empty"

    /// Every rail of the five collections, in the owner's order, with the card identifier of its rail.
    private let collectionRails = [
        (rail: "library.rail.collection.watching", card: "library.collectionCard.watching"),
        (rail: "library.rail.collection.planned", card: "library.collectionCard.planned"),
        (rail: "library.rail.collection.watched", card: "library.collectionCard.watched"),
        (rail: "library.rail.collection.postponed", card: "library.collectionCard.postponed"),
        (rail: "library.rail.collection.abandoned", card: "library.collectionCard.abandoned"),
    ]

    // MARK: Signed out

    /// Without an account the section is the local history and nothing else: no empty strips, no sign-in nudge.
    @MainActor
    func testSignedOutLibraryShowsOnlyTheHistoryRail() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.signedOut,
                UITestLaunchArguments.seedProgress,
                UITestLaunchArguments.homeProbe,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[screenIdentifier].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up"
        )

        let rail = app.descendants(matching: .any)[continueRailIdentifier].firstMatch
        XCTAssertTrue(
            rail.waitForExistence(timeout: loadTimeout),
            "The «Продолжить просмотр» rail never appeared: \(app.debugDescription)"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["\(continueRailIdentifier).title"].firstMatch.exists,
            "The rail has no title above its posters"
        )

        let cards = app.descendants(matching: .any).matching(identifier: continueCardIdentifier)
        XCTAssertTrue(
            cards.firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Продолжить просмотр» rail shows no cards"
        )
        // The fixtures were seeded; a card whose release the service no longer knows is dropped, so this is
        // the honest lower bound rather than an exact count of what the rail holds.
        XCTAssertGreaterThanOrEqual(cards.count, 3, "The seeded history did not produce three cards")

        // The bar is drawn only where a fraction exists, and the card reports that fraction as its value; a
        // card without one has an empty value. 900/1440, 300/1400 and 1200/1450 all reach this channel.
        let values = (0 ..< cards.count).compactMap { cards.element(boundBy: $0).value as? String }
        XCTAssertTrue(
            values.contains { $0.hasSuffix("%") },
            "No card reported a watched fraction, so no progress bar was drawn: \(values)"
        )
        print("Library history — cards: \(cards.count), values: \(values)")

        assertHistoryPanelNamesTheEpisode(of: cards.firstMatch, in: app)

        XCTAssertFalse(
            app.descendants(matching: .any)[favoritesRailIdentifier].firstMatch.exists,
            "A signed-out viewer got a favourites rail"
        )
        for collection in collectionRails {
            XCTAssertFalse(
                app.descendants(matching: .any)[collection.rail].firstMatch.exists,
                "A signed-out viewer got the \(collection.rail) rail"
            )
        }
        XCTAssertFalse(
            app.descendants(matching: .any)[emptyIdentifier].firstMatch.exists,
            "The section is not empty, yet it drew the empty screen"
        )

        // The panel starts expanded with focus on the section row; one press out of it collapses the panel,
        // which is the state a viewer reads the rail in, and the frame the report shows.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        attach(app, named: "library-signed-out-history")

        // A history card is a door to the same release screen the other sections push, on this section's own
        // stack, and Back must return to the rail rather than to another section.
        XCUIRemote.shared.press(.select)
        let detail = app.descendants(matching: .any)["detail.screen"].firstMatch
        XCTAssertTrue(
            detail.waitForExistence(timeout: loadTimeout),
            "Selecting a history card did not open the release screen"
        )
        attach(app, named: "library-detail-from-history")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            UITestWait.forDisappearance(of: detail, timeout: 20),
            "Back did not leave the release screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)[continueRailIdentifier].firstMatch.waitForExistence(timeout: 20),
            "Back from the release did not return to «Медиатека»"
        )
    }

    /// The regression the owner saw on the television: one release holds a pause on one episode and a
    /// finished next episode stamped newer (skip-endings and the history sync produce exactly that).
    /// The newest record used to decide the release was "nothing to continue", so the show vanished
    /// from «Продолжить просмотр» entirely. It must stay once, at the pause, and its page must offer
    /// «Продолжить».
    @MainActor
    func testPausedEpisodeWithFinishedNextStaysInHistoryAndOffersResume() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.signedOut,
                UITestLaunchArguments.seedProgress,
                UITestLaunchArguments.homeProbe,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[continueRailIdentifier].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Продолжить просмотр» never appeared"
        )
        let cards = app.descendants(matching: .any).matching(identifier: continueCardIdentifier)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: loadTimeout), "The rail shows no cards")
        // The mixed release is the newest fixture, so it is the first card. The panel is the only place
        // its episode number is readable; a finished newer record used to take the whole card away.
        let panel = app.descendants(matching: .any)["library.continue.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The history rail exposes no caption probe")
        XCTAssertTrue(
            UITestWait.until(10) { ((panel.value as? String) ?? "").contains("Блич") },
            "The first history card is not the paused release: \((panel.value as? String) ?? "no panel")"
        )
        XCTAssertTrue(
            ((panel.value as? String) ?? "").contains("Серия 3"),
            "The mixed release is represented by the finished episode instead of the pause: "
                + "\((panel.value as? String) ?? "no panel")"
        )
        attach(app, named: "library-mixed-progress")

        // The section row holds the default focus; one press right enters the rail, as in the signed-out test.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        XCUIRemote.shared.press(.select)
        let detail = app.descendants(matching: .any)["detail.screen"].firstMatch
        XCTAssertTrue(
            detail.waitForExistence(timeout: loadTimeout),
            "Selecting the mixed history card did not open its release"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["detail.resumeButton"].firstMatch
                .waitForExistence(timeout: loadTimeout),
            "The release with a pause behind a finished episode offers no «Продолжить»"
        )
        attach(app, named: "detail-mixed-progress")
    }

    /// Reads the hidden caption probe under «Продолжить просмотр» and checks what it says.
    ///
    /// The panel is `accessibilityHidden` — every card repeats its words — so the probe is the only way to read
    /// it. Two things are checked: the seeded record's episode number is named, and the percentage in the panel
    /// is the very number the card's bar was drawn from.
    @MainActor
    private func assertHistoryPanelNamesTheEpisode(of card: XCUIElement, in app: XCUIApplication) {
        let panel = app.descendants(matching: .any)["library.continue.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The history rail exposes no caption probe")
        let panelText = (panel.value as? String) ?? ""
        print("Library panel — \(panelText)")
        XCTAssertTrue(panelText.contains("Серия 3"), "The panel does not name the episode: \(panelText)")
        let cardValue = (card.value as? String) ?? ""
        XCTAssertTrue(cardValue.hasSuffix("%"), "The focused card reports no watched percent")
        let percentInPanel = cardValue.replacingOccurrences(of: "%", with: " %")
        XCTAssertTrue(
            panelText.contains(percentInPanel),
            "The panel prints a different percentage than the bar: bar \(cardValue), panel \(panelText)"
        )
    }

    /// A stored position can outlive its episode. The seeded «Герб демонов» record names episode 7 while the
    /// release publishes five, so the panel must keep the percentage and drop the number — the owner's report.
    @MainActor
    func testEpisodeNumberIsHiddenWhenTheReleasePublishesFewer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.signedOut,
                UITestLaunchArguments.seedProgress,
                UITestLaunchArguments.homeProbe,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[continueRailIdentifier].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Медиатека» never showed its history rail"
        )
        let panel = app.descendants(matching: .any)["library.continue.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The history rail exposes no caption probe")

        // Walk right until the panel describes the seeded third card; the rail starts focused on the first.
        var panelText = (panel.value as? String) ?? ""
        for _ in 0 ..< 5 where !panelText.contains("Герб демонов") {
            XCUIRemote.shared.press(.right)
            _ = UITestWait.until(3) { ((panel.value as? String) ?? "").contains("Герб демонов") }
            panelText = (panel.value as? String) ?? ""
        }
        print("Library impossibly-numbered panel — \(panelText)")
        XCTAssertTrue(
            panelText.contains("Герб демонов"),
            "The rail never focused the seeded card: \(panelText)"
        )
        XCTAssertTrue(
            panelText.contains("83 %"),
            "The panel lost the watched percent: \(panelText)"
        )
        XCTAssertFalse(
            panelText.contains("Серия 7"),
            "The panel names an episode the release does not publish: \(panelText)"
        )
        attach(app, named: "library-impossible-episode")
    }

    /// The sync switch governs the account, not the television: with it off the section still draws the local
    /// «Продолжить просмотр» rail from the device's own store. This is the half of the switch that must never
    /// regress — a viewer who does not want an account still gets resume.
    @MainActor
    func testSyncOffStillShowsTheLocalHistoryRail() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [
                UITestLaunchArguments.progressSyncOff,
                UITestLaunchArguments.seedProgress,
            ]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[screenIdentifier].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up with syncing off"
        )
        let rail = app.descendants(matching: .any)[continueRailIdentifier].firstMatch
        XCTAssertTrue(
            rail.waitForExistence(timeout: loadTimeout),
            "Turning syncing off removed the local history rail"
        )
        let cards = app.descendants(matching: .any).matching(identifier: continueCardIdentifier)
        XCTAssertTrue(
            cards.firstMatch.waitForExistence(timeout: loadTimeout),
            "The local history rail shows no cards with syncing off"
        )
        XCTAssertGreaterThanOrEqual(cards.count, 3, "The seeded history did not produce three cards with syncing off")
        attach(app, named: "library-sync-off-history")
    }

    // MARK: Signed in

    /// With a session the account rails join the history. The account's own content is unknown, so the test
    /// proves the rails that exist carry cards, and skips when the TV has neither a session nor a collection.
    @MainActor
    func testSignedInLibraryShowsTheAccountRails() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.seedProgress, UITestLaunchArguments.homeProbe]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)[screenIdentifier].firstMatch.waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up"
        )

        guard let signedIn = ShellNavigator.accountSignedIn(in: app) else {
            throw XCTSkip("The panel header never reported whether this TV is paired")
        }
        guard signedIn else {
            attach(app, named: "library-signed-out-history")
            throw XCTSkip("The simulator holds no session, so the account rails cannot be checked")
        }

        // The history is local, so this part must hold for a paired TV too.
        let history = app.descendants(matching: .any)[continueRailIdentifier].firstMatch
        XCTAssertTrue(
            history.waitForExistence(timeout: loadTimeout),
            "A paired TV lost the «Продолжить просмотр» rail"
        )

        let favorites = app.descendants(matching: .any)[favoritesRailIdentifier].firstMatch
        let collectionQueries = collectionRails.map { app.descendants(matching: .any)[$0.rail].firstMatch }
        let foundAccountRail = UITestWait.until(accountTimeout) {
            favorites.exists || collectionQueries.contains { $0.exists }
        }
        guard foundAccountRail else {
            attach(app, named: "library-signed-in-empty-account")
            throw XCTSkip(
                "This account has no favourites and no collection, so there is no account rail to check"
            )
        }

        if favorites.exists {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(identifier: "library.favoriteCard").firstMatch
                    .waitForExistence(timeout: loadTimeout),
                "The favourites rail appeared without a single card"
            )
            // The episode line belongs to the history rail only: a favourite has no watched progress behind it,
            // and its panel must read exactly as it did before this feature.
            let panel = app.descendants(matching: .any)["library.favorites.infoText"].firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The favourites rail exposes no probe")
            let panelText = (panel.value as? String) ?? ""
            print("Favourites panel — \(panelText)")
            XCTAssertFalse(
                panelText.contains("Серия"),
                "The favourites panel names an episode: \(panelText)"
            )
            XCTAssertFalse(
                panelText.contains("%"),
                "The favourites panel prints a watched percent: \(panelText)"
            )
            // The panel itself sits below the fold: one row down brings the favourites rail and its caption on
            // screen for the frame.
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.8)
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 1.5)
            attach(app, named: "library-favorites-panel")
        }
        for (index, collection) in collectionRails.enumerated() where collectionQueries[index].exists {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(identifier: collection.card).firstMatch
                    .waitForExistence(timeout: loadTimeout),
                "The rail \(collection.rail) appeared without a single card"
            )
        }

        // What this account actually has, so the run itself records which rails the frames below are of.
        print("Library rails — favourites: \(favorites.exists), collections: \(collectionQueries.map(\.exists))")

        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.5)
        attach(app, named: "library-signed-in-rails")

        // The collection rails sit below the fold; walking down repaints and scrolls the page to them.
        for _ in 0 ..< 3 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 1.2)
        }
        attach(app, named: "library-signed-in-lower-rails")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
