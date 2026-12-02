import XCTest

/// Proof that a focused card of the release page's blocks does not overlap its neighbour.
///
/// «Работа над релизом» and «Коллекции» are grids of small glass cards whose focus lift grows the card by
/// about 7.7 %. At the old gaps (20 pt) the grown card reached into its neighbours, which reads as two cards
/// on top of each other. The test measures the frames the page draws — not a screenshot — and asserts the
/// intersection, so a gap that is merely "wide enough to look right" fails here.
final class DetailSectionSpacingUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settle: TimeInterval = 0.8

    @MainActor
    func testFocusedCardsDoNotOverlapTheirNeighbours() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        openFirstRelease(in: app)

        XCTAssertTrue(
            focus("detail.staffCard", in: app, direction: .down, steps: 18),
            "Down never reached the staff grid"
        )
        Thread.sleep(forTimeInterval: settle)
        assertNoOverlap("detail.staffCard", in: app, block: "staff")
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: settle)
        assertNoOverlap("detail.staffCard", in: app, block: "staff, second card")

        XCTAssertTrue(
            focus("detail.collectionTile", in: app, direction: .down, steps: 16),
            "Down never reached the collections tiles"
        )
        Thread.sleep(forTimeInterval: settle)
        assertNoOverlap("detail.collectionTile", in: app, block: "collections")
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: settle)
        assertNoOverlap("detail.collectionTile", in: app, block: "collections, second tile")
    }

    // MARK: Assertions

    /// The focused card's frame must not intersect any other card's frame of the same block.
    @MainActor
    private func assertNoOverlap(_ identifier: String, in app: XCUIApplication, block: String) {
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", identifier))
            .allElementsBoundByIndex
        guard let focused = cards.first(where: { $0.hasFocus }) else {
            XCTFail("No card of \(block) holds focus")
            return
        }
        let frame = focused.frame
        let neighbours = cards.filter { !$0.hasFocus }.map(\.frame)
        print("SPACING \(block): focused=\(frame) neighbours=\(neighbours)")
        for neighbour in neighbours {
            XCTAssertFalse(
                frame.intersects(neighbour),
                "The focused card of \(block) at \(frame) overlaps its neighbour at \(neighbour)"
            )
        }
    }

    // MARK: Steps

    @MainActor
    private func openFirstRelease(in app: XCUIApplication) {
        let posters = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posters.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest-releases feed exposed no poster card"
        )
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element("detail.screen", in: app).waitForExistence(timeout: screenTimeout),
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

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
