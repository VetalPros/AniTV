import XCTest

/// Captures the redesigned release screen for the task report: the composed screen with the sidebar
/// collapsed, a scrolled frame that proves the page still scrolls, and the episode panel behind «Смотреть».
///
/// The assertions are deliberately cheap — the blocks exist, the page moves and the panel opens —
/// because the deliverable is the image, not a pixel comparison.
final class DetailLayoutUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let focusAttempts = 8

    @MainActor
    func testCaptureReleaseScreen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)

        XCTAssertTrue(
            element(identifier: "detail.ratingStars", in: app).waitForExistence(timeout: screenTimeout),
            "The redesigned hero shows no rating stars"
        )
        XCTAssertTrue(
            element(identifier: "detail.collectionButton", in: app).exists,
            "The redesigned hero shows no collection button"
        )
        // Let the poster and the blurred backdrop finish their network round-trip before the capture.
        Thread.sleep(forTimeInterval: 3)
        let voteElements = app.descendants(matching: .any)
            .matching(identifier: "detail.ratingVotes")
            .allElementsBoundByIndex
        for element in voteElements {
            print("VOTES AX:", element.label)
            XCTAssertTrue(
                element.label.contains(where: \.isLetter),
                "The votes element has no pluralized accessibility label: «\(element.label)»"
            )
        }
        attach(app, named: "release-detail-full")

        // Walk down the page: the synopsis stays reachable, and no episode block is on the page any more —
        // the episodes live in the panel behind «Смотреть».
        let synopsis = element(identifier: "detail.synopsisText", in: app)
        let synopsisTop = synopsis.frame.minY
        for _ in 0 ..< 5 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.7)
        }
        attach(app, named: "release-detail-scrolled")
        XCTAssertTrue(synopsis.exists, "The scrolled page lost its synopsis")
        XCTAssertLessThan(
            synopsis.frame.minY,
            synopsisTop,
            "Down presses did not scroll the release page"
        )
        XCTAssertFalse(
            element(identifier: "detail.episodeCard", in: app).exists,
            "The detail page still draws an episode block below the synopsis"
        )

        // The episodes are one press of «Смотреть» away: capture the panel that replaced the block.
        XCTAssertTrue(openPanel(in: app), "«Смотреть» did not open the episode panel")
        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "release-detail-episode-panel")
        let frame = XCUIScreen.main.screenshot()
        try? frame.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/anitv-release-detail-episode-panel.png"))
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
                        ["detail.playButton", "detail.resumeButton", "detail.synopsisToggle"]
                    )
                )
                .firstMatch.waitForExistence(timeout: screenTimeout),
            "The detail screen never took focus"
        )
    }

    /// Walks back to the hero action row and opens the episode panel with «Смотреть».
    @MainActor
    private func openPanel(in app: XCUIApplication) -> Bool {
        let panel = element(identifier: "detail.episodePanel", in: app)
        for _ in 0 ..< focusAttempts {
            for step in 0 ..< focusAttempts * 2 where !isFocused(identifier: "detail.playButton", in: app) {
                XCUIRemote.shared.press(step.isMultiple(of: 2) ? .up : .right)
                Thread.sleep(forTimeInterval: 0.5)
            }
            guard isFocused(identifier: "detail.playButton", in: app) else { return false }
            XCUIRemote.shared.press(.select)
            if panel.waitForExistence(timeout: 8) {
                return true
            }
        }
        return panel.exists
    }

    // MARK: Queries

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        // The deliverable is the image, so keep a copy where the report can point at it.
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
