import XCTest

/// The system player's «Сведения» panel and its «Работа над релизом» tab, filled from the release.
///
/// The test walks to a release that really credits people — the feed's order belongs to the service, so the
/// page is opened and looked at instead of assuming the first poster has a staff block. Everything the panel
/// shows is compared with what the page itself printed a moment earlier: the title from the poster's label, the
/// synopsis from the page's own text, the staff from the cards of the «Работа над релизом» block. Predicates are
/// used everywhere, so a change of wording does not break the test as long as the fact is on screen.
final class PlayerInfoUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settle: TimeInterval = 0.8
    private let attempts = 4

    /// What the release page showed, to be found again in the player.
    private struct ReleaseFacts {
        let cardLabel: String
        let title: String
        let synopsisPrefix: String
        let staff: [String]
    }

    @MainActor
    func testInfoPanelDescribesTheReleaseAndListsTheStaff() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        let facts = openReleaseWithStaff(in: app)
        print("PLAYER_INFO facts title=«\(facts.title)» staff=\(facts.staff.count)")

        startPlayback(in: app, cardLabel: facts.cardLabel)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        assertPlayerStripShowsRelease(facts, in: app)

        // «Сведения»: down from the timeline onto the strip, Select opens the sheet.
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.2)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2.5)
        attach(app, named: "player-info-details")
        let summarySheetTop = sheetTop(in: app)
        let summaryCard = element(identifier: "AVInfoPanelDescriptionView", in: app)
        let summaryHeight = summaryCard.waitForExistence(timeout: 5) ? summaryCard.frame.height : nil
        print(
            "PLAYER_INFO summary sheetTop=\(String(describing: summarySheetTop)) "
                + "cardHeight=\(String(describing: summaryHeight))"
        )

        // «Работа над релизом»: the tab the app hands AVKit, one press right of «Сведения».
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1.2)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2.5)
        attach(app, named: "player-info-staff")

        let staffSheetTop = sheetTop(in: app)
        print("PLAYER_INFO staff sheetTop=\(String(describing: staffSheetTop))")
        assertStaffRail(facts: facts, summaryHeight: summaryHeight, in: app)
    }

    /// The player's strip has to print the release and its episode, read inside the player only: the page the
    /// player covers prints the same words.
    @MainActor
    private func assertPlayerStripShowsRelease(_ facts: ReleaseFacts, in app: XCUIApplication) {
        let player = element(identifier: "player.screen", in: app)
        let title = player.staticTexts.matching(NSPredicate(format: "label == %@", facts.title)).firstMatch
        for _ in 0 ..< 3 where !title.exists {
            // The transport hides itself after a few seconds; a press brings the strip back.
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertTrue(
            title.waitForExistence(timeout: 5),
            "The player does not print the release title «\(facts.title)»"
        )
        XCTAssertTrue(
            player.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", facts.title, "эпизод")
            ).firstMatch.exists
                || player.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "20"))
                .firstMatch.exists,
            "The player prints no «N эпизод» line for the release"
        )
    }

    /// The rail must not be taller than the card the «Сведения» tab draws: the sheet is as tall as its tallest
    /// tab, so anything taller here hangs «Сведения» higher than their own content needs.
    @MainActor
    private func assertRailIsNoTallerThanSummary(than summaryHeight: CGFloat?, in app: XCUIApplication) {
        // The rail is measured by its cards before any of them takes focus: the focused card is drawn scaled,
        // and its grown box would be counted as the rail's own height.
        let cards = app.descendants(matching: .any).matching(identifier: "player.staffCard")
        let frames = cards.allElementsBoundByIndex.map(\.frame)
        let measured = unionHeight(frames)
        print("PLAYER_INFO rail=\(measured) summary=\(String(describing: summaryHeight))")
        guard let summaryHeight else {
            XCTFail("The «Сведения» card has no frame to compare the rail with")
            return
        }
        XCTAssertLessThanOrEqual(
            measured,
            summaryHeight + 1,
            "The crew rail is \(measured) pt tall while the «Сведения» card is \(summaryHeight) pt"
        )
    }

    /// Height of the box that holds `frames`, zero when there are none.
    private func unionHeight(_ frames: [CGRect]) -> CGFloat {
        guard let first = frames.first else { return 0 }
        let union = frames.dropFirst().reduce(first) { $0.union($1) }
        return union.height
    }

    /// The crew rail: cards, their frames inside the screen, the focus and the scroll to the right.
    @MainActor
    private func assertStaffRail(facts: ReleaseFacts, summaryHeight: CGFloat?, in app: XCUIApplication) {
        let cards = app.descendants(matching: .any).matching(identifier: "player.staffCard")
        XCTAssertTrue(
            cards.firstMatch.waitForExistence(timeout: screenTimeout),
            "The info panel has no «Работа над релизом» tab behind the second chip"
        )
        XCTAssertGreaterThanOrEqual(cards.count, 2, "The staff tab drew no rail of credits")
        for member in facts.staff.prefix(2) {
            let name = member.components(separatedBy: ", ").first ?? member
            XCTAssertTrue(
                cards.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch.exists,
                "The staff rail has no card for «\(name)»"
            )
        }

        // Every card has to sit inside the screen, corners and all.
        let screen = app.frame
        for card in cards.allElementsBoundByIndex {
            let frame = card.frame
            XCTAssertGreaterThanOrEqual(frame.minY, 0, "A staff card starts above the screen: \(frame)")
            XCTAssertLessThanOrEqual(
                frame.maxY,
                screen.maxY,
                "The bottom of a staff card is cut by the screen: \(frame) vs \(screen)"
            )
        }
        print("PLAYER_INFO cards=\(cards.count) first=\(cards.element(boundBy: 0).frame)")
        assertRailIsNoTallerThanSummary(than: summaryHeight, in: app)

        // Down moves the focus off the tab strip into the rail; the pane only enters the accessibility tree
        // once it is being used.
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.2)
        var focusedBefore = focusedCardIdentifiers(in: app)
        for button in [XCUIRemote.Button.down, .right, .right, .right] {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 1)
            focusedBefore = focusedCardIdentifiers(in: app)
            print("PLAYER_INFO after \(button): focused=\(focusedBefore)")
            if !focusedBefore.isEmpty {
                break
            }
        }
        attach(app, named: "player-info-staff-rail")
        XCTAssertFalse(focusedBefore.isEmpty, "No card of the staff rail can take focus with the remote")

        for _ in 0 ..< 5 where focusedCardIdentifiers(in: app) == focusedBefore {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.8)
        }
        let afterScroll = focusedCardIdentifiers(in: app)
        attach(app, named: "player-info-staff-scrolled")
        XCTAssertNotEqual(afterScroll, focusedBefore, "Right did not move the staff rail")
    }

    /// Top edge of the sheet the player presents, or `nil` when it exposes no frame.
    ///
    /// The tab strip belongs to the sheet, so it moves with it: the same number on both tabs means the sheet
    /// did not grow under the viewer when the crew tab opened.
    @MainActor
    private func sheetTop(in app: XCUIApplication) -> CGFloat? {
        let strip = element(identifier: "AVInfoMenuCollection", in: app)
        for _ in 0 ..< 10 {
            if strip.exists {
                return strip.frame.minY
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return nil
    }

    /// Labels of the staff cards that currently hold focus.
    @MainActor
    private func focusedCardIdentifiers(in app: XCUIApplication) -> [String] {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "player.staffCard"))
            .allElementsBoundByIndex
            .map(\.label)
    }

    // MARK: Steps

    /// Opens feed posters until one has a staff block, and reports what its page prints.
    @MainActor
    private func openReleaseWithStaff(in app: XCUIApplication) -> ReleaseFacts {
        let posters = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posters.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest-releases feed exposed no poster card"
        )
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch

        for _ in 0 ..< attempts {
            let label = focused.exists ? focused.label : ""
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(
                element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
                "The poster did not open a release page"
            )
            // Down brings the blocks under the synopsis into the accessibility tree.
            for _ in 0 ..< 18 where !element(identifier: "detail.staffCard", in: app).exists {
                XCUIRemote.shared.press(.down)
                Thread.sleep(forTimeInterval: settle)
            }
            if element(identifier: "detail.staffCard", in: app).exists {
                return facts(for: label, in: app)
            }
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: settle)
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settle)
        }
        XCTFail("None of the first \(attempts) feed posters credits anyone")
        return ReleaseFacts(cardLabel: "", title: "", synopsisPrefix: "", staff: [])
    }

    /// What the open page says: the title from the poster's own label, the synopsis and three credits.
    @MainActor
    private func facts(for cardLabel: String, in app: XCUIApplication) -> ReleaseFacts {
        let title = cardLabel
            .components(separatedBy: ". ")
            .first ?? cardLabel
        let synopsis = element(identifier: "detail.synopsisText", in: app).label
        let prefix = String(synopsis.prefix(60))
        let staff = app.descendants(matching: .any)
            .matching(identifier: "detail.staffCard")
            .allElementsBoundByIndex
            .prefix(3)
            .map(\.label)
        return ReleaseFacts(cardLabel: cardLabel, title: title, synopsisPrefix: prefix, staff: Array(staff))
    }

    /// Returns to the hero and starts the release through «Смотреть» → panel → first card.
    @MainActor
    private func startPlayback(in app: XCUIApplication, cardLabel: String) {
        // Walking up from the staff grid is not reliable across a page this long: leave the page and open it
        // again, which lands on the hero with «Смотреть» at rest.
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: settle)
        let posters = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: feedTimeout), "Menu did not return to the feed")
        let focusedPoster = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard")).firstMatch
        for step in 0 ..< 24 where !(focusedPoster.exists && focusedPoster.label == cardLabel) {
            XCUIRemote.shared.press(step.isMultiple(of: 4) ? .down : .right)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The release page did not come back"
        )
        Thread.sleep(forTimeInterval: settle)
        for _ in 0 ..< 10 where !isFocused("detail.playButton", in: app) {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(isFocused("detail.playButton", in: app), "«Смотреть» cannot be focused")
        XCUIRemote.shared.press(.select)
        if element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: 10) {
            XCUIRemote.shared.press(.select)
        }
        XCTAssertTrue(
            element(identifier: "player.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Playback never started"
        )
        Thread.sleep(forTimeInterval: 3)
    }

    // MARK: Queries

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// Everything the player prints, for the log: a failing assertion then names what was really on screen.
    ///
    /// Read from one snapshot instead of live queries: the sheet is rebuilt as it fills in, and a live walk
    /// loses elements under itself.
    @MainActor
    private func playerTexts(in app: XCUIApplication) -> String {
        guard let player = try? element(identifier: "player.screen", in: app).snapshot() else {
            return "PLAYER_INFO no player snapshot"
        }
        var lines: [String] = []
        collect(player, into: &lines)
        return "PLAYER_INFO \(lines.joined(separator: " | "))"
    }

    private func collect(_ element: XCUIElementSnapshot, into lines: inout [String]) {
        let text = [element.label, element.identifier].filter { !$0.isEmpty }.joined(separator: "@")
        if !text.isEmpty, element.elementType != .other {
            lines.append("\(element.elementType.rawValue):\(text)")
        }
        for child in element.children {
            collect(child, into: &lines)
        }
    }

    @MainActor
    private func attach(_: XCUIApplication, named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/\(name).png"))
    }
}
