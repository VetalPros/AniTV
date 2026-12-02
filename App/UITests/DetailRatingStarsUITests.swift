import XCTest

/// Proof of the ten-star score control.
///
/// Focus enters the row, Left/Right walk the stars one stop at a time, the stars up to the focused
/// one are filled as a preview, Select stores the score and a second Select on the same star takes it
/// back. The account is touched, so the original score is restored in a `defer`.
final class DetailRatingStarsUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.4
    /// Time the rate request needs before the model reconciles the optimistic value.
    private let requestTimeout: TimeInterval = 2.5

    @MainActor
    func testStarRowWalksPreviewsAndTogglesRating() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the rating stars need one.")
        }

        openFirstRelease(in: app)

        guard let original = savedScore(in: app) else {
            XCTFail("The star row exposes no numeric value")
            return
        }
        defer { restoreRating(original, in: app) }

        XCTAssertTrue(focusStarRow(in: app), "Focus never entered the star row")
        XCTAssertTrue(clampToFirstStar(in: app), "Focus did not reach the first star")

        // Entering the row is a preview of the star under focus, like the site's hover.
        XCTAssertEqual(displayedScore(in: app), 1, "The first star is not previewed as filled")

        for step in 1 ... 3 {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
            XCTAssertEqual(focusedStar(in: app), step + 1, "Right step \(step) did not land on star \(step + 1)")
            XCTAssertEqual(
                displayedScore(in: app),
                step + 1,
                "Stars 1...\(step + 1) are not filled while star \(step + 1) holds focus"
            )
        }
        assertStarGeometry(in: app)
        attach(app, named: "detail-rating-stars-focus-4b")

        // Select stores the score that is under focus.
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: requestTimeout)
        XCTAssertEqual(savedScore(in: app), 4, "Select did not store a score of 4")

        // Select on the star that already carries the score removes it.
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: requestTimeout)
        XCTAssertEqual(savedScore(in: app), 0, "A second Select on the same star did not remove the rating")
        XCTAssertEqual(
            displayedScore(in: app),
            4,
            "The preview must still show the focused star after the rating was removed"
        )
        XCTAssertEqual(
            caption(in: app),
            "detail.rating.empty",
            "The caption still names a score after the rating was removed"
        )

        // Leaving the row drops the preview and shows the saved score again.
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: settleTimeout)
        XCTAssertNil(focusedStar(in: app), "Focus stayed on the star row after Up")
        XCTAssertEqual(displayedScore(in: app), 0, "The row still previews a filled star after focus left it")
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

    /// Reaches the star row from wherever focus is and steps Down into it.
    ///
    /// Up returns to the action row (from the stars it lands on «В коллекцию»), Left walks that row
    /// back to the play button, and Down from there enters the stars. Walking Left past the play
    /// button would leave the content for the sidebar, so the walk stops there.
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
            if collectionHasFocus(in: app) || isFocused("detail.favoriteButton", in: app) {
                XCUIRemote.shared.press(.left)
            } else {
                XCUIRemote.shared.press(.up)
            }
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused("detail.playButton", in: app) || isFocused("detail.resumeButton", in: app)
    }

    /// Every star's cell is one 46 pt square on a 52 pt step, so no frame can cover its neighbour.
    ///
    /// The system focus effect is disabled on purpose: while it was on, the focused star's frame
    /// covered two cells (100 pt on a 46 pt step) and the white platter hid its neighbours.
    @MainActor
    private func assertStarGeometry(in app: XCUIApplication) {
        let frames = (1 ... 10).map { element(identifier: "detail.ratingStar.\($0)", in: app).frame }
        let side: CGFloat = 46
        let step: CGFloat = 52
        for (index, frame) in frames.enumerated() {
            XCTAssertEqual(frame.width, side, accuracy: 1.5, "Star \(index + 1) is \(frame.width) pt wide")
            XCTAssertEqual(frame.height, side, accuracy: 1.5, "Star \(index + 1) is \(frame.height) pt tall")
            guard index < frames.count - 1 else { continue }
            XCTAssertEqual(
                frames[index + 1].minX - frame.minX,
                step,
                accuracy: 1.5,
                "Stars \(index + 1) and \(index + 2) are not on a \(step) pt step"
            )
            XCTAssertLessThanOrEqual(
                frame.maxX,
                frames[index + 1].minX + 0.5,
                "Star \(index + 1) frame overlaps star \(index + 2)"
            )
        }
        XCTAssertEqual(frames[9].maxX - frames[0].minX, 9 * step + side, accuracy: 2, "The row spans the wrong width")
    }

    /// Presses Left until the first star holds focus; Left on the first star has nowhere to go.
    @MainActor
    private func clampToFirstStar(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 12 {
            if focusedStar(in: app) == 1 {
                return true
            }
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return focusedStar(in: app) == 1
    }

    /// Moves focus from the current star to `target`, one Right/Left per step.
    @MainActor
    private func focus(star target: Int, in app: XCUIApplication) -> Bool {
        guard let current = focusedStar(in: app) else { return false }
        let delta = target - current
        for _ in 0 ..< abs(delta) {
            XCUIRemote.shared.press(delta > 0 ? .right : .left)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return focusedStar(in: app) == target
    }

    /// Puts the account's original score back: selects the star of that score, or removes the score
    /// when it had none.
    @MainActor
    private func restoreRating(_ original: Int, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists, focusStarRow(in: app) else { return }
        let current = savedScore(in: app) ?? 0
        if current == original {
            return
        }
        let target = original == 0 ? current : original
        guard target > 0, clampToFirstStar(in: app), focus(star: target, in: app) else { return }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: requestTimeout)
    }

    // MARK: Queries

    /// Star under focus, or `nil` when focus is elsewhere.
    @MainActor
    private func focusedStar(in app: XCUIApplication) -> Int? {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH %@", "detail.ratingStar."))
            .firstMatch
        guard focused.exists else { return nil }
        return Int(focused.identifier.dropFirst("detail.ratingStar.".count))
    }

    /// Score the row draws: the preview of the focused star, otherwise the saved score.
    @MainActor
    private func displayedScore(in app: XCUIApplication) -> Int? {
        (element(identifier: "detail.ratingStars", in: app).value as? String).flatMap(Int.init)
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

    /// Accessibility identifier of the caption currently drawn, so the test does not depend on the
    /// language of the runner.
    @MainActor
    private func caption(in app: XCUIApplication) -> String? {
        let element = element(identifier: "detail.ratingValue", in: app)
        guard element.exists else { return nil }
        let label = element.label
        // «Оцените релиз» is the empty state; a score renders as a number in the same line.
        return label.contains(where: \.isNumber) ? "detail.rating.value" : "detail.rating.empty"
    }

    @MainActor
    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// The collection menu's focusable element is an anonymous container around its label, so the
    /// geometry of the identified button is what proves it holds focus.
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

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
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
