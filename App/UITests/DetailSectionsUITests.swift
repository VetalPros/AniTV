import XCTest

/// Proof of the three blocks the release page gained: «Работа над релизом», «Связанные релизы» and
/// «Коллекции».
///
/// The test walks what a viewer with a remote can actually walk: the first posters of the «Главная» feed.
/// A release there is opened, and if its page has no franchise the test goes back and takes the next
/// poster — the related block only exists for a release the service grouped into a multi-part franchise,
/// and the feed's order belongs to the service, not to this test. On the first release that does have one,
/// everything is asserted, block by block in the order the page draws them: the staff grid, the six counters
/// and then the franchise — the aggregate line, the focus walk through the rail and the «Вы здесь» mark on the
/// part the page is on. The counters are focus stops, which is what lets the scroll view bring the last block
/// on screen.
///
/// The pages are real: nothing here is stubbed, so the feed's content decides which release is proven.
final class DetailSectionsUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settle: TimeInterval = 0.7
    /// How many feed posters are tried before the test gives up on finding a franchise.
    private let attempts = 4

    @MainActor
    func testStaffRelatedAndCollectionsAppear() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openReleaseWithFranchise(in: app)

        XCTAssertTrue(
            element(identifier: "detail.staffTitle", in: app).waitForExistence(timeout: screenTimeout),
            "The release page shows no «Работа над релизом» block"
        )

        captureStaff(in: app)
        captureCollections(in: app)
        captureRelatedRail(in: app)
    }

    // MARK: Opening

    /// Opens feed posters one by one until a page shows the related block, which is the only block that
    /// depends on the release belonging to a franchise.
    ///
    /// The block sits below the synopsis, so the page is walked down to its staff grid first: an element
    /// of a `ScrollView` only enters the accessibility tree once the scroll has brought it near the
    /// viewport, which is why a franchise cannot be detected from the top of the page.
    @MainActor
    private func openReleaseWithFranchise(in app: XCUIApplication) {
        let posters = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posters.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest-releases feed exposed no poster card"
        )
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")

        for attempt in 0 ..< attempts {
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(
                element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
                "Poster \(attempt + 1) did not open the release page"
            )
            // Down to the staff grid brings the blocks under the synopsis into the tree; the related
            // block follows right after it.
            if focus("detail.staffCard", in: app, direction: .down, steps: 18) {
                if element(identifier: "detail.relatedTitle", in: app).exists {
                    return
                }
                // The related block closes the page now, after the collections: walk down through them.
                for _ in 0 ..< 8 {
                    XCUIRemote.shared.press(.down)
                    Thread.sleep(forTimeInterval: settle)
                    if element(identifier: "detail.relatedTitle", in: app).exists {
                        return
                    }
                }
                // Back to the grid, so the caller starts its walk from the staff block.
                _ = focus("detail.staffCard", in: app, direction: .up, steps: 6)
            }
            goBackToFeed(in: app)
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settle)
        }

        XCTFail("None of the first \(attempts) feed posters belongs to a franchise with several parts")
    }

    /// Pops the release page and waits until a poster holds focus again.
    @MainActor
    private func goBackToFeed(in app: XCUIApplication) {
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            UITestWait.forDisappearance(of: element(identifier: "detail.screen", in: app), timeout: screenTimeout),
            "Menu did not leave the release page"
        )
        let focusedPoster = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
        XCTAssertTrue(
            UITestWait.until(screenTimeout) { focusedPoster.exists },
            "The feed did not take focus back after the release page closed"
        )
    }

    // MARK: Assertions

    /// The staff grid and the six counters, both fed by the release payload itself.
    @MainActor
    private func assertStaffAndCollections(in app: XCUIApplication) {
        let staffCount = element(identifier: "detail.staffCount", in: app)
        XCTAssertTrue(staffCount.exists, "The staff block shows no count")
        let digits = staffCount.label.compactMap(\.wholeNumberValue)
        XCTAssertFalse(digits.isEmpty, "The staff count carries no number: «\(staffCount.label)»")
        let expectedStaff = digits.reduce(0) { $0 * 10 + $1 }
        XCTAssertGreaterThan(expectedStaff, 1, "The staff count reads no people: «\(staffCount.label)»")
        XCTAssertGreaterThanOrEqual(
            app.descendants(matching: .any).matching(identifier: "detail.staffCard").count,
            1,
            "The staff grid drew no credit"
        )

        // They arrive with the release, so they need no request.
        for tile in ["planned", "watching", "watched", "postponed", "abandoned", "favorites"] {
            XCTAssertTrue(
                element(identifier: "detail.collectionTile.\(tile)", in: app).exists,
                "The collections block has no «\(tile)» tile"
            )
        }
    }

    /// The block behind the franchise request, with its aggregate line built from the franchise totals.
    @MainActor
    private func assertRelatedSummary(in app: XCUIApplication) {
        let summary = element(identifier: "detail.relatedSummary", in: app)
        XCTAssertTrue(summary.exists, "The related block has no aggregate line")
        XCTAssertTrue(
            summary.label.contains("част") || summary.label.contains("part"),
            "The aggregate line lost the part count: «\(summary.label)»"
        )
        XCTAssertTrue(
            summary.label.contains("эпизод") || summary.label.contains("episode"),
            "The aggregate line lost the episode count: «\(summary.label)»"
        )
        XCTAssertTrue(
            element(identifier: "detail.relatedCount", in: app).exists,
            "The related block shows no part count"
        )
        // The «Вы здесь» mark is checked after the rail has been walked: the rail is a lazy strip, so the
        // marked part only exists while the focus is near it.
    }

    // MARK: Focus walk

    /// Walks Down into the staff grid, asserts the block and keeps the frame.
    @MainActor
    private func captureStaff(in app: XCUIApplication) {
        XCTAssertTrue(
            focus("detail.staffCard", in: app, direction: .down, steps: 18),
            "Down never reached the staff grid"
        )
        Thread.sleep(forTimeInterval: settle)
        assertStaffAndCollections(in: app)
        attach(app, named: "detail-sections-staff")
    }

    /// Reaches the rail, proves Right walks it and keeps the frame of the marked current part.
    @MainActor
    private func captureRelatedRail(in app: XCUIApplication) {
        XCTAssertTrue(
            focus("detail.related", in: app, direction: .down, steps: 24),
            "Down never reached the related rail"
        )
        Thread.sleep(forTimeInterval: settle)
        assertRelatedSummary(in: app)
        assertFocusedCardInsideRail(in: app)

        let labelBefore = focusedRailCard(in: app)?.label ?? ""
        XCTAssertFalse(labelBefore.isEmpty, "No related card holds focus")
        var labelAfter = labelBefore
        for _ in 0 ..< 6 where labelAfter == labelBefore {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settle)
            labelAfter = focusedRailCard(in: app)?.label ?? ""
        }
        XCTAssertNotEqual(labelAfter, labelBefore, "Right did not move the related rail")
        assertFocusedCardInsideRail(in: app)
        attach(app, named: "detail-sections-related")

        // The part the page is on is marked, and the rail can be walked to it: the rail is a lazy strip, so a
        // part only exists while the focus is near it.
        let current = element(identifier: "detail.relatedCurrentCard", in: app)
        for button in [XCUIRemote.Button.right, .left] {
            for _ in 0 ..< 12 where !current.exists {
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: settle)
            }
        }
        XCTAssertTrue(current.exists, "The rail never brought the part the viewer is on")
        XCTAssertFalse(
            (current.value as? String ?? "").isEmpty,
            "The marked part carries no «Вы здесь» value"
        )
    }

    /// The focused card must not be cut by the rail: the platform lift grows a 300 × 450 poster by about
    /// 7.7 % (17 pt a side), and the rail has to keep that room on both edges.
    @MainActor
    private func assertFocusedCardInsideRail(in app: XCUIApplication) {
        let rail = element(identifier: "detail.relatedRail", in: app)
        XCTAssertTrue(rail.exists, "The related rail has no frame to measure")
        guard let card = focusedRailCard(in: app) else {
            XCTFail("No related card holds focus, so the rail cannot be measured")
            return
        }
        print("RAIL rail=\(rail.frame) card=\(card.frame)")
        XCTAssertGreaterThanOrEqual(
            card.frame.minY,
            rail.frame.minY,
            "The focused related card starts above the rail: \(card.frame) vs \(rail.frame)"
        )
        XCTAssertLessThanOrEqual(
            card.frame.maxY,
            rail.frame.maxY,
            "The focused related card is cut by the bottom of the rail: \(card.frame) vs \(rail.frame)"
        )
    }

    /// The last block has to be reachable with the remote, or the page ends at the rail.
    @MainActor
    private func captureCollections(in app: XCUIApplication) {
        XCTAssertTrue(
            focus("detail.collectionTile", in: app, direction: .down, steps: 16),
            "Down never reached the collections tiles, so the last block cannot be scrolled into view"
        )
        Thread.sleep(forTimeInterval: settle)
        for tile in ["planned", "watching", "watched", "postponed", "abandoned", "favorites"] {
            XCTAssertTrue(
                element(identifier: "detail.collectionTile.\(tile)", in: app).exists,
                "The collections block has no «\(tile)» tile"
            )
        }
        attach(app, named: "detail-sections-collections")
    }

    // MARK: Helpers

    /// Presses `direction` until an element whose identifier starts with `identifier` holds focus.
    @MainActor
    private func focus(
        _ identifier: String,
        in app: XCUIApplication,
        direction: XCUIRemote.Button,
        steps: Int
    ) -> Bool {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH %@", identifier))
            .firstMatch
        for _ in 0 ..< steps {
            if focused.exists {
                return true
            }
            XCUIRemote.shared.press(direction)
            Thread.sleep(forTimeInterval: settle)
        }
        return focused.exists
    }

    /// The related-rail card that holds focus, current part included.
    @MainActor
    private func focusedRailCard(in app: XCUIApplication) -> XCUIElement? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH %@", "detail.related"))
            .firstMatch
        return element.exists ? element : nil
    }

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Keeps the frame as an attachment and as a file under `/tmp`, which is where the task report points.
    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/\(name).png"))
    }
}
