import XCTest

/// Reading, steering and captures for `PlayerEpisodeNavigationUITests`, kept out of the test class so the
/// class body stays readable (the same split `PlayerSkipUITests` uses for its hint helpers).
@MainActor
extension PlayerEpisodeNavigationUITests {
    /// What the player reports about the episode it is running.
    struct ProbeReading {
        let episode: Int
        let ended: Bool
        /// Title the player hands to the transport bar for this episode.
        let title: String
    }

    // MARK: Probe

    /// Waits for the probe and reads it.
    func requireProbe(in app: XCUIApplication) throws -> ProbeReading {
        let probe = element(identifier: "player.episodeProbe", in: app)
        guard probe.waitForExistence(timeout: screenTimeout) else {
            throw XCTSkip("The player exposes no episode probe, so the episode cannot be read")
        }
        return try XCTUnwrap(readProbe(probe), "The episode probe carries no readable value")
    }

    /// Waits until the player reports `episode`, returning what it settled on.
    func waitForEpisode(_ episode: Int, in app: XCUIApplication, timeout: TimeInterval) throws -> Int {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if readProbe(element(identifier: "player.episodeProbe", in: app))?.episode == episode {
                return episode
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return try requireProbe(in: app).episode
    }

    /// Waits until the player reports that the stream reached its end.
    func waitForEnd(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let reading = readProbe(element(identifier: "player.episodeProbe", in: app)), reading.ended {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// Parses `episode=N;ended=0|1;title=…`. The title is everything after `title=` so a name containing a
    /// semicolon still reads whole.
    func readProbe(_ probe: XCUIElement) -> ProbeReading? {
        guard probe.exists, let value = probe.value as? String else { return nil }
        var episode: Int?
        var ended = false
        for field in value.split(separator: ";") {
            let pair = field.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            if pair[0] == "episode" {
                episode = Int(pair[1])
            } else if pair[0] == "ended" {
                ended = pair[1] == "1"
            }
        }
        guard let episode else { return nil }
        let title = value.range(of: "title=").map { String(value[$0.upperBound...]) } ?? ""
        return ProbeReading(episode: episode, ended: ended, title: title)
    }

    // MARK: Transport bar

    var nextLabels: [String] {
        ["Следующая серия", "Next episode"]
    }

    var previousLabels: [String] {
        ["Предыдущая серия", "Previous episode"]
    }

    /// Custom transport-bar entries are system elements without identifiers, so they are addressed by the
    /// VoiceOver title the catalog gives them in either app language. The skip hint is excluded by identifier:
    /// its «Следующая серия» wording is a different control.
    func transportItem(_ labels: [String], in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@ AND identifier != %@", labels, "player.skipButton"))
            .firstMatch
    }

    /// Whether the system transport bar is on screen: its elapsed-time marker only exists while it is up.
    func transportBarIsUp(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)["AXElapsedTime"].firstMatch.exists
    }

    /// Opens the transport bar when it is hidden.
    func revealTransportBar(in app: XCUIApplication) {
        guard !transportBarIsUp(in: app) else { return }
        XCUIRemote.shared.press(.select)
        _ = UITestWait.until(3) { transportBarIsUp(in: app) }
    }

    /// Walks the transport bar until `element` holds focus.
    ///
    /// The bar is a system collection with its own traversal order; the custom entries sit above it, so the
    /// cycle starts with Up. Every press is checked against what holds focus, because the simulator's remote
    /// channel drops presses.
    func focus(_ element: XCUIElement, in _: XCUIApplication) -> Bool {
        let cycle: [XCUIRemote.Button] = [.up, .right, .left, .down]
        for step in 0 ..< focusAttempts * cycle.count {
            if element.exists, element.hasFocus {
                return true
            }
            XCUIRemote.shared.press(cycle[step % cycle.count])
            Thread.sleep(forTimeInterval: 0.6)
        }
        return element.exists && element.hasFocus
    }

    // MARK: Steps

    func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = extra
        app.launchForTesting()
        return app
    }

    /// Waits for the feed, opens the first release, «Смотреть», the picker's default episode and the player.
    func openFeedAndPlay(in app: XCUIApplication) {
        XCTAssertTrue(
            ShellNavigator.focus("latest.posterCard", in: app),
            "Focus never reached a poster card"
        )
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        for _ in 0 ..< focusAttempts where !isFocused(identifier: "detail.playButton", in: app) {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        XCTAssertTrue(isFocused(identifier: "detail.playButton", in: app), "«Смотреть» cannot be focused")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout),
            "«Смотреть» did not open the episode panel"
        )
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "player.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Picking an episode did not open the player"
        )
    }

    /// Closes the player and the detail screen until the feed is back.
    func leaveToFeed(in app: XCUIApplication) {
        let card = element(identifier: "latest.posterCard", in: app)
        let player = element(identifier: "player.screen", in: app)
        let detail = element(identifier: "detail.screen", in: app)
        for _ in 0 ..< 6 {
            if card.exists {
                return
            }
            guard player.exists || detail.exists else {
                _ = card.waitForExistence(timeout: 3)
                continue
            }
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        XCTAssertTrue(
            card.waitForExistence(timeout: screenTimeout),
            "Menu never brought the feed back, so the sidebar cannot be reached"
        )
    }

    /// Opens «Настройки», flips one switch and returns to the feed.
    func setSwitch(identifier: String, on: Bool, in app: XCUIApplication) -> Bool {
        leaveToFeed(in: app)
        XCTAssertTrue(ShellNavigator.open(.settings, in: app), "The sidebar never reached «Настройки»")
        guard let toggle = waitForElement(identifier: identifier, in: app),
              focusToggle(toggle, in: app) else { return false }
        if isOn(toggle) != on {
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        guard isOn(toggle) == on else { return false }
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "The sidebar never reached «Главная»")
        return true
    }

    func focusToggle(_ toggle: XCUIElement, in _: XCUIApplication) -> Bool {
        // Down walks from the sidebar into the switches; Up covers the case where focus already overshot.
        let directions: [XCUIRemote.Button] = [.down, .down, .up]
        for step in 0 ..< focusAttempts * directions.count {
            if toggle.exists, toggle.hasFocus {
                return true
            }
            XCUIRemote.shared.press(directions[step % directions.count])
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return toggle.exists && toggle.hasFocus
    }

    func waitForElement(identifier: String, in app: XCUIApplication) -> XCUIElement? {
        let element = element(identifier: identifier, in: app)
        return element.waitForExistence(timeout: screenTimeout) ? element : nil
    }

    // MARK: Queries

    func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    func isOn(_ toggle: XCUIElement) -> Bool {
        let value = (toggle.value as? String) ?? ""
        return value == "1" || value.localizedCaseInsensitiveContains("on")
            || value.localizedCaseInsensitiveContains("вкл")
    }

    func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
