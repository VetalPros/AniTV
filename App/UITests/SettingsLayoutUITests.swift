import XCTest

/// «Настройки» as a page rather than a stack: every explanation reads whole, and the remote walks both levels.
///
/// The screen used to squeeze its captions into one ellipsised line whenever a switch was added; the redesign
/// keeps them under the rows they explain, inside the 785 pt column. A one-line 17 pt caption is about 21 pt
/// tall and a wrapped one is 40 pt or more, so a frame taller than 30 pt is XCUITest's only honest signal that
/// the text was not clamped (the accessibility label stays whole even when the drawn line is cut).
final class SettingsLayoutUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.6

    /// Every explanation of «Воспроизведение», in the order it is drawn.
    private let playbackCaptions = [
        "settings.hint.caption",
        "settings.autoplay.caption",
        "settings.episodeMarking.caption",
        "settings.matchesFrameRate.caption",
    ]

    /// Every switch of «Воспроизведение», in the order focus reaches them.
    private let playbackRows = [
        "settings.openings",
        "settings.endings",
        "settings.autoplay",
        "settings.episodeMarking",
        "settings.matchesFrameRate",
    ]

    @MainActor
    func testExplanationsAreWholeAndTheRemoteWalksEveryLevel() {
        continueAfterFailure = false
        let app = launch(reset: true)

        // Level one: four section rows, focus on the first.
        XCTAssertTrue(SettingsNavigator.openRoot(in: app), "«Настройки» never showed the root list")
        for identifier in SettingsNavigator.sections.dropFirst() {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
            XCTAssertTrue(SettingsNavigator.rowHasFocus(identifier, in: app), "Down did not reach \(identifier)")
        }
        attach(app, named: "settings-root-focus-at-the-bottom")

        // Level two: «Воспроизведение».
        XCTAssertTrue(SettingsNavigator.open(0, in: app), "«Воспроизведение» never opened")
        let openings = SettingsNavigator.element(playbackRows[0], in: app)
        XCTAssertTrue(
            UITestWait.until(5) { openings.hasFocus },
            "The first switch did not take focus when the section opened"
        )
        for identifier in playbackRows.dropFirst() {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
            XCTAssertTrue(SettingsNavigator.rowHasFocus(identifier, in: app), "Down did not reach \(identifier)")
        }
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: settleTimeout)
        XCTAssertTrue(
            SettingsNavigator.rowHasFocus(playbackRows[playbackRows.count - 2], in: app),
            "Up from the last switch did not come back to the one above it"
        )

        for identifier in playbackCaptions {
            let caption = SettingsNavigator.element(identifier, in: app)
            XCTAssertTrue(caption.waitForExistence(timeout: screenTimeout), "No \(identifier) on the page")
            print("SETTINGS caption \(identifier) frame=\(caption.frame)")
            XCTAssertGreaterThan(
                caption.frame.height,
                30,
                "\(identifier) is squeezed into one ellipsised line: \(caption.frame)"
            )
        }
        XCTAssertTrue(
            SettingsNavigator.element("settings.matchesFrameRate.status", in: app).exists,
            "«Воспроизведение» does not report what the Apple TV allows"
        )
        attach(app, named: "settings-playback-captions-whole")

        // Menu returns one level, never out of «Настройки».
        XCTAssertTrue(SettingsNavigator.closeSection(in: app), "Menu did not return to the settings root")

        // «Синхронизация»: the explanation is whole and the sign-in line stays away while nothing was refused.
        XCTAssertTrue(SettingsNavigator.open(1, in: app), "«Синхронизация» never opened")
        let caption = SettingsNavigator.element("settings.progressSync.caption", in: app)
        XCTAssertTrue(caption.waitForExistence(timeout: screenTimeout), "No progress-sync explanation")
        print("SETTINGS caption settings.progressSync.caption frame=\(caption.frame)")
        XCTAssertGreaterThan(
            caption.frame.height,
            30,
            "settings.progressSync.caption is squeezed into one ellipsised line: \(caption.frame)"
        )
        XCTAssertFalse(
            SettingsNavigator.element("settings.progressSync.state", in: app).exists,
            "The settings claim the account needs a sign-in although nothing was refused"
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

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
