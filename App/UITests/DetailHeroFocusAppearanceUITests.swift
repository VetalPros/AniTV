import XCTest

/// Evidence for the owner's report about the hero action row: the system ``.glass`` button style
/// inverts its content while focused — a light platter with a dark label — but an explicit
/// `foregroundStyle` on the label wins over that inversion and the text stays white on white.
///
/// The test parks focus on «Смотреть» (the reference: the system does the inversion there), on the
/// favourite heart and on the collection entry, and keeps one screenshot of each focused frame, so
/// the three can be compared side by side without a pair of eyes on the TV.
final class DetailHeroFocusAppearanceUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.8
    private let focusAttempts = 8

    @MainActor
    func testHeroActionLabelsInvertInFocus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        openFirstRelease(in: app)

        // «Смотреть»: the system style owns the label here, so this frame is the colour reference.
        XCTAssertTrue(
            focus(identifier: "detail.playButton", in: app, pressing: .right),
            "The hero actions were not focused on «Смотреть»"
        )
        settle()
        attach(app, named: "hero-play-focused")

        // The heart: an explicit white `foregroundStyle` on the icon, so it can vanish in focus.
        XCTAssertTrue(
            focus(identifier: "detail.favoriteButton", in: app, pressing: .right),
            "Right from «Смотреть» never reached the favourite heart"
        )
        settle()
        attach(app, named: "hero-favorite-focused")

        // The collection entry: an explicit white `foregroundStyle` on the text.
        XCTAssertTrue(
            focusCollectionButton(in: app),
            "Right from the heart never reached the collection entry"
        )
        settle()
        attach(app, named: "hero-collection-focused")

        // Away from the row, the same three controls unfocused — the baseline for the comparison.
        let row = ["detail.collectionButton", "detail.favoriteButton", "detail.playButton"]
        for _ in 0 ..< focusAttempts where !focusIsOff(identifiers: row, in: app) {
            XCUIRemote.shared.press(.down)
            settle()
        }
        XCTAssertTrue(focusIsOff(identifiers: row, in: app), "Focus stayed on the hero action row")
        attach(app, named: "hero-row-unfocused")
    }

    /// Owner-facing evidence for the community counter beside the heart.
    ///
    /// Signed out on purpose: the heart is outlined there (filled means "in the favourites"), which is
    /// exactly the glyph whose focus inversion the owner doubted. The test captures the row with the
    /// heart unfocused and focused, and checks that the counter arrives as the button's value.
    @MainActor
    func testFavoriteCounterAndOutlinedHeart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.signedOut]
        app.launchForTesting()

        openFirstRelease(in: app)

        let heart = element(identifier: "detail.favoriteButton", in: app)
        XCTAssertTrue(heart.waitForExistence(timeout: screenTimeout), "The detail screen shows no favourite heart")
        XCTAssertEqual(
            heart.label,
            "В избранное",
            "A signed-out heart must be outlined and offer to add the release"
        )

        let value = (heart.value as? String) ?? ""
        XCTAssertTrue(
            value.contains("избранное"),
            "The heart carries no pluralised favourites counter in its value, got «\(value)»"
        )
        XCTAssertTrue(
            value.contains(where: \.isNumber),
            "The favourites counter has no number in it, got «\(value)»"
        )

        settle()
        attach(app, named: "hero-favorite-counter-unfocused")

        XCTAssertTrue(
            focus(identifier: "detail.favoriteButton", in: app, pressing: .right),
            "Right from the hero actions never reached the favourite heart"
        )
        settle()
        attach(app, named: "hero-favorite-counter-focused")
    }

    // MARK: Navigation

    /// Opens the first poster of the feed and waits for the detail screen to take focus.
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

    /// Presses `button` until `identifier` holds focus.
    @MainActor
    private func focus(identifier: String, in app: XCUIApplication, pressing button: XCUIRemote.Button) -> Bool {
        for _ in 0 ..< focusAttempts {
            if isFocused(identifier: identifier, in: app) {
                return true
            }
            XCUIRemote.shared.press(button)
            settle()
        }
        return isFocused(identifier: identifier, in: app)
    }

    /// Walks Right onto the collection entry, stopping as soon as it is focused.
    ///
    /// The entry is a `Menu` and focuses as an anonymous container around its label in a signed-in
    /// session, so the walk also accepts a focus frame that overlaps the button's geometry.
    @MainActor
    private func focusCollectionButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 3 {
            for _ in 0 ..< 4 {
                if isFocused(identifier: "detail.collectionButton", in: app) {
                    return true
                }
                XCUIRemote.shared.press(.right)
                settle()
            }
            XCUIRemote.shared.press(.up)
            settle()
        }
        return isFocused(identifier: "detail.collectionButton", in: app)
    }

    @MainActor
    private func settle() {
        Thread.sleep(forTimeInterval: settleTimeout)
    }

    // MARK: Queries

    @MainActor
    private func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        let target = element(identifier: identifier, in: app)
        guard target.exists else { return false }
        if target.hasFocus {
            return true
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        return focused.exists && focused.frame.intersects(target.frame)
    }

    /// True when none of `identifiers` is the focused element or overlaps its focus frame.
    @MainActor
    private func focusIsOff(identifiers: [String], in app: XCUIApplication) -> Bool {
        !identifiers.contains { isFocused(identifier: $0, in: app) }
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
        write(screenshot, named: name)
    }

    @MainActor
    private func write(_ screenshot: XCUIScreenshot, named name: String) {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
