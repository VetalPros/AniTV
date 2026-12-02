import XCTest

/// «Настройки» as the owner asked for it: a root list of four sections, and a page per section. The switches
/// are still read by the player from the same `UserDefaults` domain, so persistence here is what makes the
/// auto-skip tests meaningful — they set a switch the way a viewer would and then play.
final class SettingsUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.6
    private let menu = PosterScaleMenuDriver()

    /// The root is a list, not a page of switches: four rows, each with a chevron, and the remote walks all
    /// of them. Focus starts on the first row when the section opens.
    @MainActor
    func testRootShowsEverySectionAndFocusWalksThem() {
        continueAfterFailure = false
        let app = launch(reset: true)
        XCTAssertTrue(SettingsNavigator.openRoot(in: app), "«Настройки» never showed the root list")

        for identifier in SettingsNavigator.sections {
            XCTAssertTrue(
                SettingsNavigator.element(identifier, in: app).exists,
                "The settings root has no \(identifier) row"
            )
        }
        XCTAssertTrue(
            SettingsNavigator.rowHasFocus("settings.section.playback", in: app),
            "The first section did not take focus when the root opened"
        )
        attach(app, named: "settings-root")

        for identifier in SettingsNavigator.sections.dropFirst() {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
            XCTAssertTrue(SettingsNavigator.rowHasFocus(identifier, in: app), "Down did not reach \(identifier)")
        }
    }

    /// Openings and autoplay in one relaunch: both rows are custom capsules now, so this is the proof that
    /// Select reaches the row and that the drawn switch reports on/off the way a toggle does.
    @MainActor
    func testPlaybackSwitchesFlipAndSurviveRelaunch() {
        continueAfterFailure = false
        let app = launch(reset: true)
        XCTAssertTrue(SettingsNavigator.open(0, in: app), "«Воспроизведение» never opened")

        let openings = SettingsNavigator.element("settings.openings", in: app)
        let autoplay = SettingsNavigator.element("settings.autoplay", in: app)
        XCTAssertTrue(openings.waitForExistence(timeout: screenTimeout), "No opening switch in «Воспроизведение»")
        XCTAssertTrue(autoplay.exists, "No autoplay switch in «Воспроизведение»")
        XCTAssertTrue(
            SettingsNavigator.element("settings.matchesFrameRate.status", in: app).exists,
            "«Воспроизведение» does not say whether the Apple TV allows frame-rate matching"
        )
        attach(app, named: "settings-playback")

        XCTAssertFalse(isOn(openings), "The opening switch should start off")
        XCTAssertTrue(isOn(autoplay), "A fresh install should start the next episode by itself")
        XCTAssertTrue(flip(openings, in: app), "The opening switch never took focus")
        XCTAssertTrue(isOn(openings), "The opening switch did not turn on")
        XCTAssertTrue(flip(autoplay, in: app), "The autoplay switch never took focus")
        XCTAssertFalse(isOn(autoplay), "The autoplay switch did not turn off")

        app.terminate()
        let relaunched = launch(reset: false)
        XCTAssertTrue(SettingsNavigator.open(0, in: relaunched), "«Воспроизведение» did not reopen")
        let persistedOpenings = SettingsNavigator.element("settings.openings", in: relaunched)
        let persistedAutoplay = SettingsNavigator.element("settings.autoplay", in: relaunched)
        XCTAssertTrue(
            persistedOpenings.waitForExistence(timeout: screenTimeout),
            "«Воспроизведение» lost its switches"
        )
        XCTAssertTrue(isOn(persistedOpenings), "The opening switch did not survive a relaunch")
        XCTAssertFalse(isOn(persistedAutoplay), "The autoplay switch did not survive a relaunch")

        // Leave the app as it was found: the player tests assume the shipped defaults.
        XCTAssertTrue(flip(persistedOpenings, in: relaunched), "The opening switch never took focus after relaunch")
        XCTAssertFalse(isOn(persistedOpenings), "The opening switch did not turn back off")
        XCTAssertTrue(flip(persistedAutoplay, in: relaunched), "The autoplay switch never took focus after relaunch")
        XCTAssertTrue(isOn(persistedAutoplay), "The autoplay switch did not turn back on")
    }

    /// Progress syncing ships **on**. The section shows one switch, its explanation and — only when a write was
    /// refused — the «нужен вход» line. Turning it off must stick across a relaunch, and Menu must come back to
    /// the root list rather than out of «Настройки».
    @MainActor
    func testProgressSyncSectionTurnsOffSurvivesRelaunchAndMenuReturns() {
        continueAfterFailure = false
        let app = launch(reset: true)
        XCTAssertTrue(SettingsNavigator.open(1, in: app), "«Синхронизация» never opened")

        let sync = SettingsNavigator.element("settings.progressSync", in: app)
        XCTAssertTrue(sync.waitForExistence(timeout: screenTimeout), "No progress-sync switch in «Синхронизация»")
        XCTAssertTrue(isOn(sync), "A fresh install should keep the watch progress in the account")
        XCTAssertTrue(
            SettingsNavigator.element("settings.progressSync.caption", in: app).exists,
            "The progress-sync switch has no explanation beside it"
        )
        XCTAssertFalse(
            SettingsNavigator.element("settings.progressSync.state", in: app).exists,
            "The settings claim the account needs a sign-in although nothing was refused"
        )
        attach(app, named: "settings-sync")

        XCTAssertTrue(flip(sync, in: app), "The progress-sync switch never took focus")
        XCTAssertFalse(isOn(sync), "The progress-sync switch did not turn off")

        app.terminate()
        let relaunched = launch(reset: false)
        XCTAssertTrue(SettingsNavigator.open(1, in: relaunched), "«Синхронизация» did not reopen")
        let persisted = SettingsNavigator.element("settings.progressSync", in: relaunched)
        XCTAssertTrue(persisted.waitForExistence(timeout: screenTimeout), "«Синхронизация» lost its switch")
        XCTAssertFalse(isOn(persisted), "The progress-sync switch did not survive a relaunch")

        // Leave the app as it was found: every other launch starts from the shipped default.
        XCTAssertTrue(flip(persisted, in: relaunched), "The progress-sync switch never took focus after relaunch")
        XCTAssertTrue(isOn(persisted), "The progress-sync switch did not turn back on")

        XCTAssertTrue(SettingsNavigator.closeSection(in: relaunched), "Menu did not return to the settings root")
    }

    /// A fresh install shows 130 %; the row's value opens the six-item menu, a chosen size applies at once and
    /// survives a relaunch.
    @MainActor
    func testPosterScaleMenuShows130Applies150AndSurvivesRelaunch() {
        continueAfterFailure = false
        let app = launch(reset: true)
        XCTAssertTrue(SettingsNavigator.open(2, in: app), "«Внешний вид» never opened")

        let row = SettingsNavigator.element("settings.posterScale.row", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: screenTimeout), "«Внешний вид» has no poster-size row")
        XCTAssertTrue(
            value(row).contains("130"),
            "A fresh install should show 130 % as the current size: \(value(row))"
        )
        attach(app, named: "settings-appearance")

        XCTAssertTrue(
            SettingsNavigator.rowHasFocus("settings.posterScale.row", in: app),
            "The size row never took focus"
        )
        XCTAssertTrue(menu.choose(150, in: app), "The remote never chose the 150 % item")
        XCTAssertTrue(value(row).contains("150"), "The row did not show 150 % after the choice: \(value(row))")
        XCTAssertTrue(
            SettingsNavigator.rowHasFocus("settings.posterScale.row", in: app, timeout: 8),
            "Focus did not return to the size row after the menu closed"
        )
        attach(app, named: "settings-appearance-150")

        app.terminate()
        let relaunched = launch(reset: false)
        XCTAssertTrue(SettingsNavigator.open(2, in: relaunched), "«Внешний вид» did not reopen")
        let stored = SettingsNavigator.element("settings.posterScale.row", in: relaunched)
        XCTAssertTrue(stored.waitForExistence(timeout: screenTimeout), "«Внешний вид» lost the size row")
        XCTAssertTrue(value(stored).contains("150"), "150 % did not survive a relaunch: \(value(stored))")

        // Leave the app as it was found: the other home tests assume the shipped 130 %.
        XCTAssertTrue(menu.choose(130, in: relaunched), "The remote never chose the 130 % item")
        XCTAssertTrue(value(stored).contains("130"), "130 % did not come back: \(value(stored))")
    }

    /// The open section is a path on the shell, not state inside `TabView`'s content: switching to «Главная» and
    /// back must land on «Синхронизация», exactly like an open release survives the same switch.
    @MainActor
    func testOpenSectionSurvivesASectionSwitch() {
        continueAfterFailure = false
        let app = launch(reset: true)
        XCTAssertTrue(SettingsNavigator.open(1, in: app), "«Синхронизация» never opened")

        XCTAssertTrue(ShellNavigator.open(.home, in: app), "«Главная» never opened")
        XCTAssertTrue(ShellNavigator.select(.settings, in: app), "«Настройки» never came back")
        XCTAssertTrue(
            SettingsNavigator.element("settings.progressSync", in: app).waitForExistence(timeout: screenTimeout),
            "Coming back to «Настройки» closed the section instead of restoring the shell's path"
        )
    }

    // MARK: Steps

    @MainActor
    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "settings")
        if reset {
            app.launchArguments.append(UITestLaunchArguments.resetSettings)
        }
        app.launchForTesting()
        return app
    }

    /// Whether a row reads as on, from its accessibility value. The custom capsule row reports "1"/"0" the way
    /// the system toggle did, which keeps every other suite's assumption true.
    @MainActor
    private func isOn(_ row: XCUIElement) -> Bool {
        let value = (row.value as? String) ?? ""
        return value == "1" || value.localizedCaseInsensitiveContains("on")
            || value.localizedCaseInsensitiveContains("вкл")
    }

    @MainActor
    private func value(_ row: XCUIElement) -> String {
        (row.value as? String) ?? ""
    }

    /// Focuses a row (Down walks the column) and selects it. Focus already on the row makes the walk a no-op.
    @MainActor
    private func flip(_ element: XCUIElement, in _: XCUIApplication) -> Bool {
        for _ in 0 ..< 12 {
            if element.hasFocus {
                XCUIRemote.shared.press(.select)
                Thread.sleep(forTimeInterval: settleTimeout)
                return true
            }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return false
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
