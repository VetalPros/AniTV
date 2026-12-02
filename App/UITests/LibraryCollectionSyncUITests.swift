import XCTest

/// Proves the regression the owner reported: a title moved into a collection from a release screen shows up in
/// «Медиатека»'s rail without relaunching the app, and leaving the collection takes it out again.
///
/// The mutation goes through the real collection menu (``CollectionMenuDriver``), exactly like
/// `DetailCollectionMenuUITests`, and the release is put back where it was in a `defer` if the run breaks: the
/// account is the owner's, and a failed test must not leave a status behind.
final class LibraryCollectionSyncUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 60
    private let detailTimeout: TimeInterval = 30
    private let railTimeout: TimeInterval = 30

    private let menu = CollectionMenuDriver()

    private let historyCardIdentifier = "library.continueCard"
    private let plannedRailIdentifier = "library.rail.collection.planned"
    private let plannedCardIdentifier = "library.collectionCard.planned"

    @MainActor
    func testCollectionChangeAppearsInTheLibraryWithoutRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.seedProgress, UITestLaunchArguments.libraryProbe]
        app.launchForTesting()

        XCTAssertTrue(
            element("library.rail.continue", in: app).waitForExistence(timeout: screenTimeout),
            "«Медиатека» never showed its history rail"
        )
        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator holds no session, so the collection rails cannot be checked")
        }

        XCTAssertTrue(focusHistoryCard(in: app), "Focus never reached the history rail")
        let sourceLabel = focusedLabel(in: app)
        XCTAssertFalse(sourceLabel.isEmpty, "The history card exposes no label")
        XCTAssertTrue(openFocusedCard(in: app), "The history card did not open the release screen")
        let original = menu.buttonValue(in: app)
        // A run that ends normally leaves the release in no collection — its shipped state — so only a broken
        // run has to put it back where it found it.
        var finished = false
        defer {
            if !finished, let original {
                restoreCollection(original, in: app)
            }
        }
        attach(app, named: "library-before-collection-change")

        // If the release already sits in «В планах» the first step is the removal, so that adding it below is
        // a real change and the rail has to grow.
        if CollectionMenuDriver.statuses[0].labels.contains(original ?? "") {
            XCTAssertTrue(menu.choose("remove", in: app), "The collection menu did not remove the release")
            XCTAssertTrue(backToLibrary(in: app), "Back did not return to «Медиатека»")
            XCTAssertTrue(
                UITestWait.forDisappearance(of: plannedCard(sourceLabel, in: app), timeout: 20),
                "The removed release stayed in «В планах»"
            )
            XCTAssertTrue(focusHistoryCard(in: app), "Focus never reached the history rail again")
            XCTAssertTrue(openFocusedCard(in: app), "The history card did not reopen the release screen")
        }

        XCTAssertTrue(menu.choose("PLANNED", in: app), "The collection menu did not accept «В планах»")
        XCTAssertEqual(
            menu.buttonValue(in: app),
            CollectionMenuDriver.statuses[0].labels[0],
            "The release button does not show the status that was just chosen"
        )

        XCTAssertTrue(backToLibrary(in: app), "Back did not return to «Медиатека»")
        XCTAssertTrue(
            element(plannedRailIdentifier, in: app).waitForExistence(timeout: railTimeout),
            "«В планах» is not on screen after the release was added"
        )
        let added = plannedCard(sourceLabel, in: app)
        XCTAssertTrue(
            added.waitForExistence(timeout: 20),
            "The release did not appear in «В планах» without a relaunch"
        )
        // The rail sits below the fold, so the frame that proves the change walks focus down to it. The walk
        // waits for the in-place refresh the return started: a rail that swaps its cards under the focus engine
        // loses the focus for a frame, and the next press then skips it.
        waitForNetworkQuiet(in: app)
        XCTAssertTrue(focusCollectionCard(in: app), "Focus never reached the cards of «В планах»")
        attach(app, named: "library-planned-added")

        // The reverse case: taking it out again must shorten the same rail, again without a relaunch. The card
        // is opened from the rail itself, which also proves it is the release that was just added.
        XCTAssertTrue(openFocusedCard(in: app), "The card in «В планах» did not open the release screen")
        XCTAssertTrue(menu.choose("remove", in: app), "The collection menu did not remove the release")
        XCTAssertTrue(backToLibrary(in: app), "Back did not return to «Медиатека»")
        XCTAssertTrue(
            UITestWait.forDisappearance(of: added, timeout: 20),
            "The removed release stayed in «В планах» without a relaunch"
        )
        if element(plannedRailIdentifier, in: app).exists {
            _ = focusCollectionCard(in: app)
        }
        attach(app, named: "library-planned-removed")
        finished = true
    }

    // MARK: Library side

    /// Puts focus on a card of «Продолжить просмотр», the section's first rail.
    @MainActor
    private func focusHistoryCard(in app: XCUIApplication) -> Bool {
        guard enterLibraryContent(in: app) else { return false }
        for _ in 0 ..< 4 {
            if waitForFocus(historyCardIdentifier, in: app) {
                return true
            }
            XCUIRemote.shared.press(.up)
        }
        return waitForFocus(historyCardIdentifier, in: app)
    }

    /// Walks Down until a card of «В планах» holds focus, so the rail is on screen for the frame.
    @MainActor
    private func focusCollectionCard(in app: XCUIApplication) -> Bool {
        guard enterLibraryContent(in: app) else { return false }
        for _ in 0 ..< 10 {
            if plannedCardIsOnScreen(in: app) {
                return true
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 2)
        }
        return plannedCardIsOnScreen(in: app)
    }

    /// Whether one of «В планах»'s cards is in the visible band of the screen.
    ///
    /// The rail itself reports a frame in the scroll content's coordinate space, so its position says nothing
    /// about what is visible; a card's frame does, and it is what the frame below is taken for.
    @MainActor
    private func plannedCardIsOnScreen(in app: XCUIApplication) -> Bool {
        if plannedCardHasFocus(in: app) {
            return true
        }
        let card = app.descendants(matching: .any).matching(identifier: plannedCardIdentifier).firstMatch
        guard card.exists else { return false }
        return card.frame.minY > 120 && card.frame.minY < 1000
    }

    /// Waits until «Медиатека» stops asking the service, read from the probe's request counter.
    @MainActor
    private func waitForNetworkQuiet(in app: XCUIApplication, timeout: TimeInterval = 40) {
        var last = -1
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let requests = (element("library.requests", in: app).value as? String).flatMap(Int.init) ?? -1
            if requests >= 0, requests == last {
                return
            }
            last = requests
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Whether the focused element is one of «В планах»'s cards.
    ///
    /// The identifier is the fast path, but the focus engine sometimes reports a card it has just focused as an
    /// anonymous container for as long as it holds focus. Geometry identifies it then: the same release also sits
    /// in «Продолжить просмотр» with the same label, so a label match alone would accept the history card.
    @MainActor
    private func plannedCardHasFocus(in app: XCUIApplication) -> Bool {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return false }
        if focused.identifier == plannedCardIdentifier {
            return true
        }
        let rail = element(plannedRailIdentifier, in: app)
        guard rail.exists else { return false }
        return rail.frame.contains(CGPoint(x: focused.frame.midX, y: focused.frame.midY))
    }

    /// Waits until a card with `identifier` holds focus.
    ///
    /// The accessibility snapshot reports the focus a beat after the engine moves it — and for one frame it
    /// reports the new row as an anonymous container — so a single read after a press misses cards in the middle
    /// of a walk and walks straight past them.
    @MainActor
    private func waitForFocus(_ identifier: String, in app: XCUIApplication) -> Bool {
        UITestWait.until(2, poll: 0.2) { focusedIdentifier(in: app) == identifier }
    }

    /// Puts focus inside the section's rails.
    ///
    /// Dismissing a pushed release hands focus back to the system panel, where Down walks the section rows
    /// instead of the rails; one Right from there lands on a card again. The walk is verified rather than
    /// assumed, so a missed press cannot silently turn the vertical walk into a sidebar walk.
    @MainActor
    private func enterLibraryContent(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 4 {
            if contentHasFocus(in: app) {
                return true
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.6)
        }
        return contentHasFocus(in: app)
    }

    /// Whether the focused element belongs to «Медиатека»'s content rather than to the system panel.
    @MainActor
    private func contentHasFocus(in app: XCUIApplication) -> Bool {
        focusedIdentifier(in: app).hasPrefix("library.")
    }

    /// Identifier of the focused element, or an empty string for the anonymous containers the panel reports.
    @MainActor
    private func focusedIdentifier(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard element.exists else { return "" }
        return element.identifier
    }

    @MainActor
    private func focusedLabel(in app: XCUIApplication) -> String {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1"))
            .firstMatch.label
    }

    /// Selects the focused card and waits for the release screen, which arrives over the network.
    @MainActor
    private func openFocusedCard(in app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.select)
        guard element("detail.screen", in: app).waitForExistence(timeout: detailTimeout) else {
            return false
        }
        // The hero actions take focus once the release has loaded; the menu walk needs them focused.
        return app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "hasFocus == 1 AND identifier IN %@",
                    ["detail.playButton", "detail.resumeButton"]
                )
            )
            .firstMatch.waitForExistence(timeout: detailTimeout)
    }

    /// Back closes the release screen and waits for the pop to finish.
    ///
    /// The section's own screen stays in the tree while a release is pushed on top of it, so its existence is
    /// not proof of anything; the detail going away is. The short settle afterwards lets the focus engine
    /// restore a card before the next step walks the rails.
    @MainActor
    private func backToLibrary(in app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.menu)
        let detail = element("detail.screen", in: app)
        _ = UITestWait.forDisappearance(of: detail, timeout: 20)
        let back = element("library.screen", in: app).waitForExistence(timeout: 5)
        Thread.sleep(forTimeInterval: 0.8)
        return back
    }

    /// The card of `label` inside «В планах», found by the label the history card carried.
    private func plannedCard(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "identifier == %@ AND label == %@",
                    plannedCardIdentifier,
                    label
                )
            )
            .firstMatch
    }

    /// Puts the release back into `original` after the test, quietly: a restore must not turn a passing test
    /// into a failing one, and it must not add a second failure behind a real one.
    @MainActor
    private func restoreCollection(_ original: String, in app: XCUIApplication) {
        if element("detail.screen", in: app).exists {
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: 2)
        }
        guard element("library.rail.continue", in: app).waitForExistence(timeout: 15),
              focusHistoryCard(in: app),
              openFocusedCard(in: app),
              menu.open(in: app)
        else {
            return
        }
        if let status = CollectionMenuDriver.statuses.first(where: { $0.labels.contains(original) }) {
            _ = menu.choose(status.id, in: app)
        } else {
            _ = menu.choose("remove", in: app)
        }
        Thread.sleep(forTimeInterval: 1.5)
    }

    // MARK: Queries

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attach(_: XCUIApplication, named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
