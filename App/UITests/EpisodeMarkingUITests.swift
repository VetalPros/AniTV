import XCTest

/// The ▶❚❚ button of the episode panel: one press marks the focused episode watched, a second press drops the
/// mark, and the card confirms each press with a plate that fades by itself.
///
/// The gesture must be real, so the whole path runs through the remote: a feed card opens the release, «Смотреть»
/// opens the panel, and the play/pause button of the remote is what writes the mark. Nothing here uses a long
/// press or a context menu — the feature has neither.
///
/// The first test runs with `-uiTestingProgressSuite`, which moves the release screen's records into a throwaway
/// domain: the episodes start unmarked whatever the simulator holds, and the mark this test makes cannot outlive
/// it. The plate is stretched by `-uiTestingMarkNoticeLifetime` so the test can read it and photograph it; the
/// production lifetime is 1.5 s and is not part of what the test proves.
final class EpisodeMarkingUITests: XCTestCase {
    let feedTimeout: TimeInterval = 60
    let screenTimeout: TimeInterval = 30

    // MARK: Marking on

    /// The journey the owner asked for: ▶❚❚ marks the episode, the card says «Просмотрено» and its bar fills;
    /// pressing ▶❚❚ again says «Не просмотрено» and the bar empties. The plate goes away by itself and the panel
    /// stays open throughout.
    @MainActor
    func testPlayPauseMarksTheFocusedEpisodeAndThePlateFadesByItself() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunchArguments.resetSettings,
            UITestLaunchArguments.progressSuite,
        ] + UITestLaunchArguments.markNoticeLifetime(6)
        app.launchForTesting()
        openFirstRelease(in: app)
        openEpisodePanel(in: app)

        let card = focusedEpisodeCard(in: app)
        let plate = app.descendants(matching: .any)[EpisodeMarkingIdentifiers.plate].firstMatch
        XCTAssertEqual(card.value as? String, "", "The throwaway suite already holds a position for this episode")
        XCTAssertFalse(plate.exists, "The card shows a confirmation before anything was pressed")

        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(
            plate.waitForExistence(timeout: 10),
            "▶❚❚ did not confirm the mark on the card: \(app.debugDescription)"
        )
        XCTAssertEqual(plate.label, "Просмотрено", "The plate does not name the new state")
        XCTAssertTrue(
            UITestWait.until(5) { (card.value as? String) == "100%" },
            "The marked episode's bar is not full: \(String(describing: card.value))"
        )
        XCTAssertTrue(
            panelStillOpen(in: app),
            "Marking an episode closed the panel instead of leaving it up"
        )
        attach(app, named: "panel-watched")
        EpisodeMarkingShots.write(XCUIScreen.main.screenshot(), named: "panel-watched")

        // The plate is feedback, not a state: it has to go away on its own.
        XCTAssertTrue(
            UITestWait.forDisappearance(of: plate, timeout: 20),
            "The «Просмотрено» plate never faded"
        )
        XCTAssertEqual(
            card.value as? String,
            "100%",
            "The bar emptied when the confirmation faded, so the mark is only drawn on the plate"
        )

        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(plate.waitForExistence(timeout: 10), "▶❚❚ did not confirm the unmark on the card")
        XCTAssertEqual(plate.label, "Не просмотрено", "The second press did not announce the dropped mark")
        XCTAssertTrue(
            UITestWait.until(5) { (card.value as? String) != "100%" },
            "The bar stayed full after the mark was dropped: \(String(describing: card.value))"
        )
        attach(app, named: "panel-unwatched")
        EpisodeMarkingShots.write(XCUIScreen.main.screenshot(), named: "panel-unwatched")

        XCTAssertTrue(
            UITestWait.forDisappearance(of: plate, timeout: 20),
            "The «Не просмотрено» plate never faded"
        )
        XCTAssertTrue(panelStillOpen(in: app), "The panel closed on the second press")
    }

    // MARK: Marking off

    /// The settings switch is the whole feature's gate. It is turned off through its own row — the way a viewer
    /// would — and then ▶❚❚ on a panel card must change nothing at all: no plate, no bar, no store write the card
    /// can see.
    @MainActor
    func testTurningTheSwitchOffMakesPlayPauseDoNothing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunchArguments.resetSettings,
            UITestLaunchArguments.progressSuite,
        ] + UITestLaunchArguments.opening(section: "settings")
        app.launchForTesting()

        XCTAssertTrue(SettingsNavigator.open(0, in: app), "«Воспроизведение» never opened")
        let row = SettingsNavigator.element(EpisodeMarkingIdentifiers.setting, in: app)
        XCTAssertTrue(
            row.waitForExistence(timeout: screenTimeout),
            "The marking switch is missing from «Воспроизведение»"
        )
        XCTAssertTrue(
            SettingsNavigator.rowHasFocus("settings.openings", in: app),
            "The playback page did not start focus on its first switch"
        )
        // The row sits after the autoplay caption; walk down until it holds the remote.
        for _ in 0 ..< 8 where !SettingsNavigator.rowHasFocus(EpisodeMarkingIdentifiers.setting, in: app) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(
            SettingsNavigator.rowHasFocus(EpisodeMarkingIdentifiers.setting, in: app),
            "Down never reached the marking switch"
        )
        XCTAssertEqual(row.value as? String, "1", "The marking switch does not ship on")
        XCTAssertTrue(
            SettingsNavigator.element("settings.episodeMarking.caption", in: app).exists,
            "The marking switch has no caption explaining the gesture"
        )
        attach(app, named: "settings-row")
        EpisodeMarkingShots.write(XCUIScreen.main.screenshot(), named: "settings-row")

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            UITestWait.until(5) { (row.value as? String) == "0" },
            "Select did not turn the marking switch off"
        )

        // The detail screen reads the switch when it appears, so walking to a release now is enough.
        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» could not be opened after «Настройки»")
        openFirstRelease(in: app)
        openEpisodePanel(in: app)

        let card = focusedEpisodeCard(in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The panel never focused an episode card")
        let valueBefore = card.value as? String ?? ""
        let plate = app.descendants(matching: .any)[EpisodeMarkingIdentifiers.plate].firstMatch

        XCUIRemote.shared.press(.playPause)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(plate.exists, "▶❚❚ confirmed a mark although the marking switch is off")
        XCTAssertEqual(
            card.value as? String ?? "",
            valueBefore,
            "▶❚❚ changed the episode although the marking switch is off"
        )
        XCTAssertTrue(panelStillOpen(in: app), "▶❚❚ closed the panel although the marking switch is off")
    }

    // MARK: Evidence

    @MainActor
    func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// Identifiers the two episode-marking suites share.
enum EpisodeMarkingIdentifiers {
    /// The plate an episode card draws after ▶❚❚.
    static let plate = "detail.episodeCard.markState"
    /// The switch in «Настройки» → «Воспроизведение».
    static let setting = "settings.episodeMarking"
}
