import XCTest

/// Captures the redesigned release screen for the task report: the composed screen with the sidebar
/// collapsed, and a scrolled frame that proves the synopsis and the episode grid are still reachable.
///
/// The assertions are deliberately cheap — the new blocks exist and the composed layout rendered —
/// because the deliverable is the image, not a pixel comparison.
final class DetailLayoutUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30

    @MainActor
    func testCaptureReleaseScreen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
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

        // Walk down the page so the capture also holds the full-width synopsis and the episode grid.
        for _ in 0 ..< 5 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.7)
        }
        attach(app, named: "release-detail-scrolled")
    }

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
