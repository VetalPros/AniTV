import XCTest

/// Holds the line under the owner's first recorded bug: the «Серии» segment of the caption panel must be on screen
/// together with the title when focus lands, not a second later.
///
/// The catalogue carries no episodes, so the range comes from the release detail. The rail prefetches the cards
/// in and around the visible window; this test walks the first ten cards of «Самое актуальное» and measures, for
/// every card, how long after the title the «Серии» segment appears. A range that is already cached makes the two
/// arrive in the same probe read; the dwell plus a detail request put them about half a second apart, which is
/// what the owner saw.
final class RailEpisodeRangeUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let homeProbe = "-uiTestingHomeProbe"

    /// The release's published episodes are the service's data: a card that still has no range after the wait is
    /// reported rather than failed, but the first ten must yield enough ranges to make the measurement mean
    /// something.
    @MainActor
    func testEpisodeRangeArrivesWithTheTitle() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = [homeProbe]
        app.launchForTesting()

        XCTAssertTrue(
            app.descendants(matching: .any)["home.rail.latest"].firstMatch.waitForExistence(timeout: loadTimeout),
            "The «Самое актуальное» rail never appeared"
        )
        let panel = app.descendants(matching: .any)["home.rail.latest.infoText"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: loadTimeout), "The rail exposes no caption panel")
        XCTAssertTrue(focusLatestCard(in: app), "Focus never reached a card of «Самое актуальное»")
        XCTAssertTrue(moveToFirstLatestCard(in: app), "Focus never reached the first «Самое актуальное» card")
        // Let the first card's panel settle, so its title is the baseline the next focus change is compared to.
        Thread.sleep(forTimeInterval: 2)

        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertGreaterThan(cards.count, 2, "The rail must offer cards to walk through")

        var previousTitle = panelTitle(in: panel)
        XCTAssertFalse(previousTitle.isEmpty, "The caption panel starts with an empty title")

        var measured: [Int] = []
        var missing: [Int] = []
        for card in 2 ... 10 {
            XCUIRemote.shared.press(.right)
            let started = Date()
            var titleAt: TimeInterval?
            var episodesAt: TimeInterval?
            var value = ""
            while Date().timeIntervalSince(started) < 4 {
                value = (panel.value as? String) ?? ""
                let title = title(of: value)
                let elapsed = Date().timeIntervalSince(started)
                if titleAt == nil, !title.isEmpty, title != previousTitle {
                    titleAt = elapsed
                }
                if titleAt != nil, hasEpisodes(value) {
                    episodesAt = elapsed
                    break
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
            guard let titleAt else {
                XCTFail("Focus never moved to card \(card): the panel still says «\(previousTitle)»")
                return
            }
            previousTitle = title(of: value)
            if let episodesAt {
                let delta = episodesAt - titleAt
                measured.append(card)
                print(
                    "EPISODE-RANGE card=\(card) titleAtMs=\(Int(titleAt * 1000))"
                        + " episodesAtMs=\(Int(episodesAt * 1000)) deltaMs=\(Int(delta * 1000))"
                        + " value=«\(value)»"
                )
                XCTAssertLessThanOrEqual(
                    delta,
                    0.25,
                    "On card \(card) the «Серии» piece arrived \(Int(delta * 1000)) ms after the title:"
                        + " «\(value)»"
                )
            } else {
                missing.append(card)
                print("EPISODE-RANGE card=\(card) titleAtMs=\(Int(titleAt * 1000)) episodes=none value=«\(value)»")
            }
        }
        XCTAssertGreaterThanOrEqual(
            measured.count,
            8,
            "Only \(measured.count) of the first ten cards produced an episode range; missing: \(missing)"
        )
        attach(app, named: "home-episode-range-timing")
    }

    // MARK: Focus

    @MainActor
    private func focusLatestCard(in app: XCUIApplication) -> Bool {
        for step in 0 ..< 16 {
            if focusedCard(in: app).exists {
                return true
            }
            // Right leaves the sidebar for the rail; Down covers a focus already inside the section.
            XCUIRemote.shared.press(step.isMultiple(of: 2) ? .right : .down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return focusedCard(in: app).exists
    }

    /// Moves focus to the leftmost card, so the ten steps of the timing test are ten different releases.
    @MainActor
    private func moveToFirstLatestCard(in app: XCUIApplication) -> Bool {
        let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        let first = cards.element(boundBy: 0)
        guard first.exists else { return false }
        for _ in 0 ..< 30 {
            let focused = focusedCard(in: app)
            guard focused.exists else { return false }
            if abs(focused.frame.minX - first.frame.minX) < 2 {
                return true
            }
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.25)
        }
        return false
    }

    @MainActor
    private func focusedCard(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
    }

    // MARK: Probe

    /// The title line of a probe value shaped `"title | metadata"`.
    private func title(of value: String) -> String {
        value.components(separatedBy: " | ").first ?? ""
    }

    /// The title line of the panel probe; the probe reports `"title | metadata"`.
    private func panelTitle(in probe: XCUIElement) -> String {
        title(of: (probe.value as? String) ?? "")
    }

    /// Whether the probe value carries the «Серии» piece, in either app language.
    private func hasEpisodes(_ value: String) -> Bool {
        value.contains("Серии") || value.contains("Episodes")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
