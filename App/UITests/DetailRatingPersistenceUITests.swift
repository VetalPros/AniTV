import XCTest

/// Proof that a score the viewer gives stays on the release after the screen is left and opened again.
///
/// The owner's report was the opposite: rate a release, press Menu straight away, open the release
/// again and the stars are empty with «Оцените релиз» under them. The score has to be written by
/// something that outlives the detail screen, and the screen has to read back what the service kept.
///
/// The account is touched, so the original score is restored in a `defer`.
final class DetailRatingPersistenceUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.5
    /// Time the rate request needs when nothing on screen waits for it.
    private let requestTimeout: TimeInterval = 4

    @MainActor
    func testScoreSurvivesLeavingTheScreen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the rating needs one.")
        }

        openFirstRelease(in: app)
        guard let original = savedScore(in: app) else {
            XCTFail("The star row exposes no numeric value")
            return
        }
        let synopsis = element(identifier: "detail.synopsisText", in: app).label
        let target = original == 6 ? 5 : 6

        defer { restore(original, synopsis: synopsis, in: app) }

        // Rate and leave at once, the way the owner did: no pause to let the request finish.
        XCTAssertTrue(focusStarRow(in: app), "The star row cannot be focused with the remote")
        XCTAssertTrue(selectStar(target, in: app), "The stars did not reach \(target)")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            UITestWait.forDisappearance(of: element(identifier: "detail.screen", in: app), timeout: screenTimeout),
            "Menu did not leave the release screen"
        )

        // Whatever the write needs, it has to finish without the screen that started it.
        Thread.sleep(forTimeInterval: requestTimeout)

        XCTAssertTrue(reopenSameRelease(synopsis: synopsis, in: app), "The release did not reopen")
        _ = UITestWait.until(requestTimeout) { savedScore(in: app) == target }
        XCTAssertEqual(
            savedScore(in: app),
            target,
            "The score of \(target) is gone after leaving and reopening the release"
        )
        let caption = element(identifier: "detail.ratingValue", in: app).label
        XCTAssertTrue(
            caption.contains("\(target)"),
            "The caption under the stars does not name the score: «\(caption)»"
        )
        attach(app, named: "detail-rating-after-reopen")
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

    /// Opens the release whose synopsis is `synopsis` again, from the feed focus left behind.
    ///
    /// The feed returns focus to the poster that was opened, so Select reopens the same release;
    /// the synopsis proves it instead of trusting the order of the feed.
    @MainActor
    private func reopenSameRelease(synopsis: String, in app: XCUIApplication) -> Bool {
        guard ShellNavigator.focus("latest.posterCard", in: app) else { return false }
        XCUIRemote.shared.press(.select)
        guard element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout) else {
            return false
        }
        let shown = element(identifier: "detail.synopsisText", in: app)
        _ = UITestWait.until(screenTimeout) { shown.exists && !shown.label.isEmpty }
        return shown.exists && shown.label == synopsis
    }

    /// Reaches the star row from wherever focus is and steps Down into it.
    @MainActor
    private func focusStarRow(in app: XCUIApplication) -> Bool {
        if focusedStar(in: app) != nil {
            return true
        }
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
            if isFocused("detail.collectionButton", in: app) || isFocused("detail.favoriteButton", in: app) {
                XCUIRemote.shared.press(.left)
            } else {
                XCUIRemote.shared.press(.up)
            }
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused("detail.playButton", in: app) || isFocused("detail.resumeButton", in: app)
    }

    /// Focuses the star of `target` and presses Select, one step per star, without waiting afterwards.
    @MainActor
    private func selectStar(_ target: Int, in app: XCUIApplication) -> Bool {
        guard target > 0, focusStarRow(in: app) else { return false }
        for _ in 0 ..< 12 where focusedStar(in: app) != 1 {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        if let focused = focusedStar(in: app), focused != target {
            let delta = target - focused
            for _ in 0 ..< abs(delta) {
                XCUIRemote.shared.press(delta > 0 ? .right : .left)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
        }
        guard focusedStar(in: app) == target else { return false }
        XCUIRemote.shared.press(.select)
        return true
    }

    /// Puts the account's original score back, reopening the release when the screen was left.
    @MainActor
    private func restore(_ original: Int, synopsis: String, in app: XCUIApplication) {
        guard app.state == .runningForeground else { return }
        if !element(identifier: "detail.screen", in: app).exists {
            guard reopenSameRelease(synopsis: synopsis, in: app) else { return }
        }
        guard focusStarRow(in: app) else { return }
        let current = savedScore(in: app) ?? 0
        guard current != original else { return }
        if original == 0 {
            // Selecting the star that carries the score removes it.
            let star = current
            guard star > 0 else { return }
            for _ in 0 ..< 12 where focusedStar(in: app) != 1 {
                XCUIRemote.shared.press(.left)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
            if let focused = focusedStar(in: app), focused != star {
                for _ in 0 ..< abs(star - focused) {
                    XCUIRemote.shared.press(star > focused ? .right : .left)
                    Thread.sleep(forTimeInterval: settleTimeout)
                }
            }
            guard focusedStar(in: app) == star else { return }
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: requestTimeout)
            return
        }
        _ = selectStar(original, in: app)
        Thread.sleep(forTimeInterval: requestTimeout)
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
