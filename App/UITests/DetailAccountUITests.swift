import XCTest

/// Proof of the two account-backed surfaces the release screen has: the ten-star rating and the
/// native collection menu.
///
/// The signed-out half needs no account and is deterministic (`-uiTestingSignedOut`). The signed-in
/// half runs against the simulator's disposable account: it reads the current state, changes it,
/// checks that the interface followed, and restores the original state in a `defer`.
final class DetailAccountUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.5
    private let menuTimeout: TimeInterval = 12
    private let requestTimeout: TimeInterval = 2.5

    /// Collections in the order the menu draws them.
    private let collectionIDs = ["PLANNED", "WATCHED", "WATCHING", "POSTPONED", "ABANDONED"]

    /// Expected names of the statuses as the button publishes its accessibility value.
    private let collectionNames = [
        "PLANNED": ["Запланировано", "Planned"],
        "WATCHED": ["Просмотрено", "Watched"],
        "WATCHING": ["Смотрю", "Watching"],
        "POSTPONED": ["Отложено", "Postponed"],
        "ABANDONED": ["Брошено", "Dropped"],
    ]

    // MARK: Signed out

    @MainActor
    func testSignedOutRatingAndCollectionInviteToSignIn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.signedOut]
        app.launchForTesting()
        openFirstRelease(in: app)

        // The rating block explains how to pair instead of offering live stars.
        let ratingMessage = element(identifier: "detail.ratingMessage", in: app)
        XCTAssertTrue(
            ratingMessage.waitForExistence(timeout: screenTimeout),
            "A signed-out release screen shows no sign-in invitation under the rating"
        )
        XCTAssertFalse(ratingMessage.label.isEmpty, "The rating invitation is empty")

        // The row exists, disabled: walking to it must not focus a star.
        let stars = element(identifier: "detail.ratingStars", in: app)
        XCTAssertTrue(stars.exists, "The ten-star row is missing")
        XCTAssertEqual(stars.value as? String, "0", "A signed-out screen shows a non-zero own rating")
        XCTAssertFalse(focusStarRow(in: app), "The star row takes focus without a session")

        // «В коллекцию» explains the same thing and must not open the menu.
        XCTAssertTrue(focusCollectionButton(in: app), "«В коллекцию» cannot be focused")
        XCUIRemote.shared.press(.select)
        let collectionMessage = element(identifier: "detail.collectionMessage", in: app)
        XCTAssertTrue(
            collectionMessage.waitForExistence(timeout: screenTimeout),
            "Pressing «В коллекцию» without a session showed no sign-in invitation"
        )
        XCTAssertFalse(collectionMessage.label.isEmpty, "The collection invitation is empty")
        XCTAssertFalse(
            element(identifier: "collectionMenu.option.PLANNED", in: app).exists,
            "The collection menu opened without a session"
        )
        XCTAssertTrue(element(identifier: "detail.screen", in: app).exists, "The screen left the detail page")
        attach(app, named: "detail-account-signed-out")
    }

    // MARK: Signed in

    @MainActor
    func testRatingAndCollectionRoundTripOnSignedInAccount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the signed-in rating/collection test needs one.")
        }

        openFirstRelease(in: app)

        guard let originalRating = savedScore(in: app) else {
            throw XCTSkip("The star row exposes no numeric value")
        }
        let originalCollection = collectionValue(in: app)

        // Best effort: whatever else fails, put the account back the way it was.
        defer {
            if app.state == .runningForeground {
                restoreCollection(originalCollection, in: app)
                restoreRating(originalRating, in: app)
            }
        }

        try exerciseCollection(original: originalCollection, in: app)
        try exerciseRating(original: originalRating, in: app)
    }

    /// Sets a status the release was not in, verifies the button followed, then restores it.
    @MainActor
    private func exerciseCollection(original: String?, in app: XCUIApplication) throws {
        let target = original == collectionNames["WATCHING"]?.first ? "PLANNED" : "WATCHING"
        XCTAssertTrue(applyCollection(target, in: app), "The menu did not accept «\(target)»")
        XCTAssertEqual(
            collectionValue(in: app),
            collectionNames[target]?.first,
            "The button does not show the status that was just chosen"
        )
        attach(app, named: "detail-account-collection")

        if let original {
            restoreCollection(original, in: app)
            XCTAssertEqual(collectionValue(in: app), original, "The original collection status was not restored")
        } else {
            XCTAssertTrue(removeFromCollections(in: app), "The release was not removed from its collections")
            XCTAssertTrue((collectionValue(in: app) ?? "").isEmpty, "The release is still in a collection")
        }
    }

    /// Puts a score on a star, checks the row reports it, then restores the original score.
    @MainActor
    private func exerciseRating(original: Int, in app: XCUIApplication) throws {
        let target = original == 7 ? 8 : 7
        XCTAssertTrue(focusStarRow(in: app), "The star row cannot be focused with the remote")
        XCTAssertTrue(setRating(target, in: app), "The stars did not reach \(target)")
        Thread.sleep(forTimeInterval: requestTimeout)
        XCTAssertEqual(savedScore(in: app), target, "The rating was not kept after Select")
        attach(app, named: "detail-account-rating")

        XCTAssertTrue(setRating(original, in: app), "The rating did not return to \(original)")
        Thread.sleep(forTimeInterval: requestTimeout)
        XCTAssertEqual(savedScore(in: app), original, "The original rating was not restored")
    }

    // MARK: Steps

    /// Opens the first poster of the feed and waits for its detail screen to take focus.
    @MainActor
    private func openFirstRelease(in app: XCUIApplication) {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posterCards.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest releases feed exposed no poster card"
        )
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(
                    NSPredicate(
                        format: "hasFocus == 1 AND identifier IN %@",
                        ["detail.playButton", "detail.resumeButton"]
                    )
                )
                .firstMatch.waitForExistence(timeout: screenTimeout),
            "The hero actions never took focus"
        )
    }

    /// Reaches «В коллекцию»: Up clamps to the action row, then Right walks the row.
    @MainActor
    private func focusCollectionButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 6 {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        for _ in 0 ..< 8 {
            if collectionHasFocus(in: app) {
                return true
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return collectionHasFocus(in: app)
    }

    /// The menu's focusable element is an anonymous container around its label, so the geometry of
    /// the identified button is what proves it holds focus.
    @MainActor
    private func collectionHasFocus(in app: XCUIApplication) -> Bool {
        let button = element(identifier: "detail.collectionButton", in: app)
        guard button.exists else { return false }
        if button.hasFocus {
            return true
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        return focused.exists && focused.frame.intersects(button.frame)
    }

    /// Opens the collection menu with Select and waits for one of its rows.
    @MainActor
    private func openCollectionMenu(in app: XCUIApplication) -> Bool {
        guard focusCollectionButton(in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.until(menuTimeout) { collectionMenuIsOpen(in: app) }
    }

    @MainActor
    private func collectionMenuIsOpen(in app: XCUIApplication) -> Bool {
        collectionIDs.contains { element(identifier: "collectionMenu.option.\($0)", in: app).exists }
    }

    /// Focuses the popup cell that carries `identifier`, presses Select and waits for the menu to go.
    @MainActor
    private func selectMenuRow(_ identifier: String, in app: XCUIApplication) -> Bool {
        let cell = app.collectionViews
            .containing(.any, identifier: identifier)
            .firstMatch
            .cells
            .containing(.any, identifier: identifier)
            .firstMatch
        guard cell.waitForExistence(timeout: menuTimeout) else { return false }
        // The popup opens on the row that is marked — the current status — so the walk first clamps
        // to the top and then steps Down to the wanted row by its position in the menu.
        for _ in 0 ..< 8 {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        for _ in 0 ..< menuIndex(of: identifier) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard cell.hasFocus else { return false }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: settleTimeout)
        return UITestWait.until(menuTimeout) { !collectionMenuIsOpen(in: app) }
    }

    /// Position of a menu row, counting from the first status; «Убрать» is the last row.
    private func menuIndex(of identifier: String) -> Int {
        collectionIDs.firstIndex { identifier == "collectionMenu.option.\($0)" } ?? collectionIDs.count
    }

    /// Menu identifier of the status a button value names, or `nil` when the value is unknown.
    private func collectionIdentifier(for value: String) -> String? {
        collectionIDs.first { collectionNames[$0]?.contains(value) == true }
    }

    /// Opens the menu, chooses the status, and proves the button followed.
    @MainActor
    private func applyCollection(_ identifier: String, in app: XCUIApplication) -> Bool {
        guard openCollectionMenu(in: app),
              selectMenuRow("collectionMenu.option.\(identifier)", in: app) else { return false }
        return collectionValue(in: app) == collectionNames[identifier]?.first
    }

    @MainActor
    private func removeFromCollections(in app: XCUIApplication) -> Bool {
        guard openCollectionMenu(in: app), selectMenuRow("collectionMenu.remove", in: app) else { return false }
        return (collectionValue(in: app) ?? "").isEmpty
    }

    /// Reaches the star row from wherever focus is and steps Down into it.
    ///
    /// Up returns to the action row (from the stars it lands on «В коллекцию»), Left walks that row
    /// back to the play button, and Down from there enters the stars. Walking Left past the play
    /// button would leave the content for the sidebar, so the walk stops there.
    @MainActor
    private func focusStarRow(in app: XCUIApplication) -> Bool {
        guard focusPlayButton(in: app) else { return false }
        for _ in 0 ..< 6 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
            if focusedStar(in: app) != nil {
                return true
            }
        }
        return false
    }

    /// Puts focus on «Смотреть»/«Продолжить»: Up reaches the action row, Left walks it to its start.
    @MainActor
    private func focusPlayButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 8 {
            if isFocused("detail.playButton", in: app) || isFocused("detail.resumeButton", in: app) {
                return true
            }
            if collectionHasFocus(in: app) || isFocused("detail.favoriteButton", in: app) {
                XCUIRemote.shared.press(.left)
            } else {
                XCUIRemote.shared.press(.up)
            }
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused("detail.playButton", in: app) || isFocused("detail.resumeButton", in: app)
    }

    /// Focuses the star of `target` and presses Select, one step per star.
    ///
    /// Pressing the star that already carries the score removes it, so `0` is reached by selecting
    /// the star of the current score again.
    @MainActor
    private func setRating(_ target: Int, in app: XCUIApplication) -> Bool {
        guard focusStarRow(in: app) else { return false }
        let current = savedScore(in: app) ?? 0
        let star = target == 0 ? current : target
        guard star > 0 else { return true }
        for _ in 0 ..< 12 where focusedStar(in: app) != 1 {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        if let focused = focusedStar(in: app), focused != star {
            let delta = star - focused
            for _ in 0 ..< abs(delta) {
                XCUIRemote.shared.press(delta > 0 ? .right : .left)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
        }
        guard focusedStar(in: app) == star else { return false }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: requestTimeout)
        return savedScore(in: app) == target
    }

    @MainActor
    private func restoreCollection(_ original: String?, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists, collectionValue(in: app) != original else { return }
        let identifier = original.flatMap(collectionIdentifier(for:))
        if let identifier {
            _ = applyCollection(identifier, in: app)
        } else {
            _ = removeFromCollections(in: app)
        }
        Thread.sleep(forTimeInterval: 1.5)
    }

    @MainActor
    private func restoreRating(_ original: Int, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists, savedScore(in: app) != original else { return }
        _ = setRating(original, in: app)
    }

    // MARK: Queries

    @MainActor
    private func focusedStar(in app: XCUIApplication) -> Int? {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH %@", "detail.ratingStar."))
            .firstMatch
        guard focused.exists else { return nil }
        return Int(focused.identifier.dropFirst("detail.ratingStar.".count))
    }

    /// Saved score, read from the «выбрано» state of the stars: the site marks every star up to the
    /// current score, so the number of selected stars is the score.
    @MainActor
    private func savedScore(in app: XCUIApplication) -> Int? {
        guard element(identifier: "detail.ratingStars", in: app).exists else { return nil }
        return (1 ... 10).reduce(0) { count, score in
            count + (element(identifier: "detail.ratingStar.\(score)", in: app).isSelected ? 1 : 0)
        }
    }

    /// Current collection name published as the button's accessibility value; `nil` when in none.
    @MainActor
    private func collectionValue(in app: XCUIApplication) -> String? {
        guard let value = element(identifier: "detail.collectionButton", in: app).value as? String,
              !value.isEmpty else { return nil }
        return value
    }

    @MainActor
    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
