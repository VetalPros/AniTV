import XCTest

/// «Настройки» as a page rather than a stack: every explanation reads whole, and the remote walks the whole
/// page.
///
/// The screen grew a fifth switch («Синхронизация прогресса») and the fixed `VStack` ran past the height of the
/// television, so SwiftUI squeezed every caption into one ellipsised line — visible on the frame
/// `SettingsUITests` used to attach. The screen scrolls now, like «Главная» and «Расписание», and this suite
/// is the proof that it stayed that way: a one-line `callout` caption is about 21 pt tall and a wrapped one is
/// 40 pt or more, so a frame taller than 30 pt is XCUITest's only honest signal that the text was not clamped
/// (the accessibility label stays whole even when the drawn line is cut).
final class SettingsLayoutUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.6

    /// Every explanation on the screen, in the order it is drawn.
    private let captionIdentifiers = [
        "settings.autoplay.caption",
        "settings.matchesFrameRate.caption",
        "settings.hint.caption",
        "settings.progressSync.caption",
    ]

    /// Every switch, in the order focus reaches them.
    private let switchIdentifiers = [
        "settings.openings",
        "settings.endings",
        "settings.autoplay",
        "settings.matchesFrameRate",
        "settings.progressSync",
    ]

    @MainActor
    func testExplanationsAreWholeAndTheRemoteWalksThePage() {
        continueAfterFailure = false
        let app = launch()
        openSettings(in: app)

        for identifier in captionIdentifiers {
            let caption = element(identifier, in: app)
            XCTAssertTrue(caption.waitForExistence(timeout: screenTimeout), "No \(identifier) on the settings screen")
            print("SETTINGS caption \(identifier) frame=\(caption.frame)")
            XCTAssertGreaterThan(
                caption.frame.height,
                30,
                "\(identifier) is squeezed into one ellipsised line: \(caption.frame)"
            )
        }
        XCTAssertFalse(
            element("settings.progressSync.state", in: app).exists,
            "The settings claim the account needs a sign-in although nothing was refused"
        )
        attach(app, named: "settings-captions-whole")

        // The first switch takes focus on entry: with the page scrolling, nothing else may steal it.
        let openings = element(switchIdentifiers[0], in: app)
        XCTAssertTrue(
            UITestWait.until(5) { openings.hasFocus },
            "The first switch did not take focus when the section opened"
        )
        for identifier in switchIdentifiers.dropFirst() {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: settleTimeout)
            XCTAssertTrue(isFocused(identifier, in: app), "Down did not reach \(identifier)")
        }

        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: settleTimeout)
        XCTAssertTrue(anyChipIsFocused(in: app), "Down from the last switch did not reach the poster sizes")

        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: settleTimeout)
        XCTAssertTrue(
            isFocused("settings.progressSync", in: app),
            "Up from the poster sizes did not return to the last switch; the scroll lost the focus"
        )
        attach(app, named: "settings-focus-at-the-bottom")
    }

    // MARK: Steps

    /// Launches with the shipped defaults, so the switch positions are the same on every run.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.resetSettings]
        app.launchForTesting()
        return app
    }

    /// Walks focus into the sidebar and opens «Настройки» (ADR 0028: the panel replaced the tab bar).
    @MainActor
    private func openSettings(in app: XCUIApplication) {
        XCTAssertTrue(ShellNavigator.open(.settings, in: app), "The sidebar never reached «Настройки»")
        XCTAssertTrue(
            element("settings.screen", in: app).waitForExistence(timeout: screenTimeout),
            "Selecting the settings row did not open the settings screen"
        )
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(_ identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    @MainActor
    private func anyChipIsFocused(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH 'settings.posterScale.'"))
            .firstMatch.exists
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
