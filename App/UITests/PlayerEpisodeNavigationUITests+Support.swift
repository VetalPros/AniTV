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
    ///
    /// A direction first: while a skip pill holds focus Select presses the pill (the episode that starts inside
    /// its ending offers one straight away), and a direction the pill row cannot use falls through to the
    /// player. With nothing of ours focused AVKit answers direction presses itself without passing them up
    /// (measured on the simulator 2026-12-06), so Select follows as the fallback — it is only pressed when the
    /// offer is over, which is the one case where it cannot skip anything.
    func revealTransportBar(in app: XCUIApplication) {
        guard !transportBarIsUp(in: app) else { return }
        let offerIsUp = element(identifier: "player.skipButton", in: app).exists
        let sequence: [XCUIRemote.Button] = offerIsUp ? [.down, .up] : [.down, .up, .select]
        for button in sequence {
            XCUIRemote.shared.press(button)
            if UITestWait.until(4) { transportBarIsUp(in: app) } {
                return
            }
        }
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

    /// The episode the release opened from the feed has to be able to start for the test at hand.
    enum EpisodeNeed {
        /// An episode with a playable episode on either side of it.
        case neighbours
        /// An episode followed by another playable one.
        case following
        /// An episode with a playable episode before it — the last one of a release with more than one.
        case previous

        /// What the message says when no card of the feed offers it.
        var wanted: String {
            switch self {
            case .neighbours: "at least three playable episodes: one of them must have an episode on either side"
            case .following: "at least two playable episodes: the one played must have a next one"
            case .previous: "more than one playable episode: the last one must have a previous"
            }
        }
    }

    /// How many cards of «Самое актуальное» a test walks through before giving up.
    static let feedAttempts = 8

    /// Walks the feed's cards until one release can start the episode the test needs, then starts it.
    ///
    /// The feed is today's: a release can have one episode while the test needs three, and taking the first
    /// card made these tests depend on the front page of the day. Opening and leaving a release are the
    /// ordinary steps — Select, «Смотреть», Menu — so the walk is exactly what a viewer would do, and the
    /// panel it stops on is the panel the episode picker already starts on.
    func openFeedAndPlay(in app: XCUIApplication, needing need: EpisodeNeed) throws {
        XCTAssertTrue(
            ShellNavigator.focus("latest.posterCard", in: app),
            "Focus never reached a poster card"
        )
        var tried = Set<String>()
        for attempt in 0 ..< Self.feedAttempts {
            if let title = focusedFeedCard(in: app) {
                // The feed is a row: Right at its end stays on the same card, so the second sight of a title
                // means there is nothing left to try.
                if tried.contains(title) {
                    break
                }
                tried.insert(title)
            }
            XCUIRemote.shared.press(.select)
            guard element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout) else {
                throw XCTSkip("Card \(attempt + 1) of the feed did not open a release")
            }
            focusPlayButton(in: app)
            guard isFocused(identifier: "detail.playButton", in: app) else {
                XCTFail("«Смотреть» cannot be focused on the release opened from card \(attempt + 1)")
                return
            }
            XCUIRemote.shared.press(.select)
            guard element(identifier: "detail.episodePanel", in: app).waitForExistence(timeout: screenTimeout) else {
                XCTFail("«Смотреть» did not open the episode panel on card \(attempt + 1)")
                return
            }
            if panelSatisfies(need, in: app) {
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(
                    element(identifier: "player.screen", in: app).waitForExistence(timeout: screenTimeout),
                    "Picking an episode did not open the player"
                )
                return
            }
            closePanelAndRelease(in: app)
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        let scope = tried.isEmpty ? "the first \(Self.feedAttempts) cards" : "the \(tried.count) cards checked"
        XCTFail("No card of «Самое актуальное» offered a release with \(need.wanted); \(scope).")
    }

    /// Moves focus from the release's first button to «Смотреть».
    func focusPlayButton(in app: XCUIApplication) {
        for _ in 0 ..< focusAttempts where !isFocused(identifier: "detail.playButton", in: app) {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
    }

    /// Whether the episode the panel starts on satisfies `need`.
    ///
    /// The panel opens with the picker's episode focused, and its cards carry the ordinal in the label; the
    /// playable ones are the enabled cards. The question is therefore answered on the detail screen, before a
    /// stream is started for a release that cannot serve the test.
    func panelSatisfies(_ need: EpisodeNeed, in app: XCUIApplication) -> Bool {
        let cards = app.descendants(matching: .any).matching(identifier: "detail.episodeCard")
        _ = cards.firstMatch.waitForExistence(timeout: 10)
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "detail.episodeCard"))
            .firstMatch
        // The panel takes focus a moment after it slides in; asking before that would skip a release that
        // does qualify.
        _ = UITestWait.until(5) { focused.exists }
        let playable = cards.allElementsBoundByIndex.filter(\.isEnabled)
        guard focused.exists, let index = playable.firstIndex(where: { $0.label == focused.label }) else {
            return false
        }
        switch need {
        case .neighbours: return index > 0 && index < playable.count - 1
        case .following: return index < playable.count - 1
        case .previous: return index > 0
        }
    }

    /// The title of the poster card holding the remote, when the feed itself has focus.
    func focusedFeedCard(in app: XCUIApplication) -> String? {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "latest.posterCard"))
            .firstMatch
        return focused.exists ? focused.label : nil
    }

    /// Menu out of the panel and out of the release, back to the feed.
    func closePanelAndRelease(in app: XCUIApplication) {
        XCUIRemote.shared.press(.menu)
        _ = UITestWait.until(5) { !self.element(identifier: "detail.episodePanel", in: app).exists }
        for _ in 0 ..< 3 where element(identifier: "detail.screen", in: app).exists {
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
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
        // The switches live one level down, on «Воспроизведение».
        guard SettingsNavigator.open(0, in: app, timeout: screenTimeout),
              let toggle = waitForElement(identifier: identifier, in: app),
              focusToggle(toggle, in: app) else { return false }
        if isOn(toggle) != on {
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        guard isOn(toggle) == on else { return false }
        // Back to the settings root before steering the panel: a pushed page keeps focus off the sidebar.
        XCTAssertTrue(SettingsNavigator.closeSection(in: app), "The settings root did not come back")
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
