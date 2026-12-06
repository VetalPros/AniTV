import XCTest

/// Steps, queries and readings for `PlayerSkipUITests`, kept out of the test class so the class body
/// stays within the lint limit (the same split `PlayerEpisodeNavigationUITests` uses).
@MainActor
extension PlayerSkipUITests {
    // MARK: Steps

    func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = extra
        app.launchForTesting()
        return app
    }

    /// Closes the player and the detail screen until the feed is back.
    func leaveToFeed(in app: XCUIApplication) {
        let card = element(identifier: "latest.posterCard", in: app)
        let player = element(identifier: "player.screen", in: app)
        let detail = element(identifier: "detail.screen", in: app)
        // Player → detail → feed. Menu is pressed **only** while one of those covers is on screen: at the
        // section root a Menu press hands the screen to tvOS itself, and the app then cannot reach the
        // sidebar at all (that is how this helper used to fail when the feed was merely still loading).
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
        // The player is a full-screen cover and the sidebar deliberately is not drawn over it, so the
        // panel can only be reached after the player is closed.
        leaveToFeed(in: app)
        XCTAssertTrue(openSection(.settings, in: app), "The sidebar never reached «Настройки»")
        // The switches live on the «Воспроизведение» page, one Select into the settings root.
        guard SettingsNavigator.open(0, in: app, timeout: screenTimeout),
              let toggle = waitForElement(identifier: identifier, in: app),
              focusToggle(toggle, in: app) else { return false }
        let currentlyOn = isOn(toggle)
        if currentlyOn != on {
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        guard isOn(toggle) == on else { return false }
        // Back to the settings root before steering the panel: a pushed page keeps focus off the sidebar and
        // the next call would otherwise press Select somewhere in the page instead of a section row.
        XCTAssertTrue(SettingsNavigator.closeSection(in: app), "The settings root did not come back")
        XCTAssertTrue(openSection(.home, in: app), "The sidebar never reached «Главная»")
        return true
    }

    func focusToggle(_ toggle: XCUIElement, in _: XCUIApplication) -> Bool {
        // Down walks from the sidebar into the switches; Up covers the case where focus already overshot
        // into the second one.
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

    /// Walks focus into the sidebar and opens `section` (ADR 0028: the panel replaced the tab bar).
    func openSection(_ section: ShellSection, in app: XCUIApplication) -> Bool {
        ShellNavigator.open(section, in: app, settle: settleTimeout)
    }

    /// Waits for the feed, opens the first release, «Смотреть», the picker's default episode and the player.
    func openFeedAndPlay(in app: XCUIApplication) {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        _ = posterCards.firstMatch.waitForExistence(timeout: 10)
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

    func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists {
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return !element.exists
    }

    func waitForElement(identifier: String, in app: XCUIApplication) -> XCUIElement? {
        let element = element(identifier: identifier, in: app)
        return element.waitForExistence(timeout: screenTimeout) ? element : nil
    }

    // MARK: Queries

    func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Whether AVKit's transport bar is on screen. Its elapsed-time readout only exists while the bar is open.
    func transportBarIsUp(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)["AXElapsedTime"].firstMatch.exists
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

    enum SegmentKind: String {
        case opening
        case ending
    }

    /// What the player's probe reports about the episode and the segment it is inside.
    struct ProbeReading {
        let episode: Int
        let ended: Bool
        let segmentEnd: Double?
    }

    /// Reads the probe, when the launch asked for it.
    func readProbe(in app: XCUIApplication) -> ProbeReading? {
        let probe = element(identifier: "player.episodeProbe", in: app)
        guard probe.exists, let value = probe.value as? String else { return nil }
        var episode: Int?
        var ended = false
        var segmentEnd: Double?
        for field in value.split(separator: ";") {
            let pair = field.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "episode": episode = Int(pair[1])
            case "ended": ended = pair[1] == "1"
            case "segmentEnd": segmentEnd = Double(pair[1])
            default: continue
            }
        }
        guard let episode else { return nil }
        return ProbeReading(episode: episode, ended: ended, segmentEnd: segmentEnd)
    }

    func requireProbe(in app: XCUIApplication) throws -> ProbeReading {
        let probe = element(identifier: "player.episodeProbe", in: app)
        guard probe.waitForExistence(timeout: screenTimeout) else {
            throw XCTSkip("The player exposes no episode probe, so the segment cannot be read")
        }
        return try XCTUnwrap(readProbe(in: app), "The episode probe carries no readable value")
    }

    /// End of the skippable segment the playhead is inside, read from the probe.
    func segmentEnd(in app: XCUIApplication) throws -> Double {
        let reading = try requireProbe(in: app)
        return try XCTUnwrap(reading.segmentEnd, "The player reports no active skip segment")
    }

    /// Waits until the player reports an episode other than `ordinal`.
    func waitForEpisode(otherThan ordinal: Int, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let reading = readProbe(in: app), reading.episode != ordinal {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return readProbe(in: app)?.episode != ordinal
    }

    /// Waits for the pill and checks its wording names the segment.
    func requirePill(_ pill: XCUIElement, kind: SegmentKind) throws {
        guard pill.waitForExistence(timeout: hintTimeout) else {
            throw XCTSkip("The episode played here has no usable \(kind.rawValue) in the API")
        }
        let expected = kind == .opening ? "опенинг" : "эндинг"
        XCTAssertTrue(
            pill.label.localizedCaseInsensitiveContains(expected),
            "The pill is worded «\(pill.label)», expected it to name the \(expected)"
        )
    }

    /// Waits until an element carrying `identifier` exists with `text` in its label.
    ///
    /// A predicate over the app's tree rather than `exists` followed by `label`: the pills are rebuilt between
    /// two offers, and reading a label off an element that vanished in between throws instead of returning false.
    func waitForLabel(
        containing text: String,
        of identifier: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text))
            .firstMatch
            .waitForExistence(timeout: timeout)
    }

    /// Whole seconds the primary pill's ring shows, read from the button's accessibility value.
    func countdown(in app: XCUIApplication) -> Int? {
        guard let value = element(identifier: "player.skipButton", in: app).value as? String else { return nil }
        return Int(value)
    }

    func waitForFocus(_ element: XCUIElement, in _: XCUIApplication) -> Bool {
        let deadline = Date().addingTimeInterval(focusWindow)
        while Date() < deadline {
            if element.exists, element.hasFocus {
                return true
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return element.exists && element.hasFocus
    }

    func playhead(in app: XCUIApplication) -> Int? {
        let marker = app.descendants(matching: .any)["AXElapsedTime"].firstMatch
        let deadline = Date().addingTimeInterval(15)
        var revealed = false
        while Date() < deadline {
            if !revealed {
                XCUIRemote.shared.press(.select)
                revealed = true
            }
            Thread.sleep(forTimeInterval: 1)
            if marker.exists {
                let parts = marker.label.split(separator: ":").compactMap { Int($0) }
                if parts.count == 2, parts[0] * 60 + parts[1] > 0 {
                    XCUIRemote.shared.press(.select)
                    Thread.sleep(forTimeInterval: settleTimeout)
                    return parts[0] * 60 + parts[1]
                }
            }
        }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: settleTimeout)
        return nil
    }
}
