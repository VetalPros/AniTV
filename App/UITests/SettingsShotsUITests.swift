import UIKit
import XCTest

/// The five frames of the settings redesign, written as 1920 × 1080 PNGs to `.build/settings-redesign/`.
///
/// The frames are the deliverable: root, «Воспроизведение», «Синхронизация», «Внешний вид» with its system menu
/// open, and «Об этом приложении». Each shot prints its own path and the instant it was taken, so the report
/// can quote both instead of guessing.
final class SettingsShotsUITests: XCTestCase {
    private let settleTimeout: TimeInterval = 1.2
    private let menu = PosterScaleMenuDriver()

    @MainActor
    func testSettingsRedesignFrames() {
        continueAfterFailure = false
        let app = launch()

        XCTAssertTrue(SettingsNavigator.openRoot(in: app), "«Настройки» never showed the root list")
        Thread.sleep(forTimeInterval: settleTimeout)
        capture(app, named: "settings-root")

        XCTAssertTrue(SettingsNavigator.open(0, in: app), "«Воспроизведение» never opened")
        XCTAssertTrue(
            SettingsNavigator.element("settings.openings", in: app).waitForExistence(timeout: 20),
            "«Воспроизведение» never drew its switches"
        )
        Thread.sleep(forTimeInterval: settleTimeout)
        capture(app, named: "settings-playback")

        XCTAssertTrue(SettingsNavigator.closeSection(in: app), "Menu did not return to the root")
        XCTAssertTrue(SettingsNavigator.open(1, in: app), "«Синхронизация» never opened")
        XCTAssertTrue(
            SettingsNavigator.element("settings.progressSync", in: app).waitForExistence(timeout: 20),
            "«Синхронизация» never drew its switch"
        )
        Thread.sleep(forTimeInterval: settleTimeout)
        capture(app, named: "settings-sync")

        XCTAssertTrue(SettingsNavigator.closeSection(in: app), "Menu did not return to the root")
        XCTAssertTrue(SettingsNavigator.open(2, in: app), "«Внешний вид» never opened")
        XCTAssertTrue(menu.open(in: app), "The poster-size menu never opened")
        Thread.sleep(forTimeInterval: settleTimeout)
        capture(app, named: "settings-appearance-menu")

        // Close the popup first, then leave the section: one Menu press is the menu's, the next the stack's.
        XCUIRemote.shared.press(.menu)
        _ = UITestWait.until(10) { !menu.isOpen(in: app) }
        Thread.sleep(forTimeInterval: 0.6)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(UITestWait.until(15) { SettingsNavigator.element("settings.section.about", in: app).exists },
                      "The root did not come back after the appearance page")
        XCTAssertTrue(
            SettingsNavigator.moveFocus(to: "settings.section.about", in: app),
            "Focus never reached «Об этом приложении»"
        )
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            SettingsNavigator.element("settings.about.version", in: app).waitForExistence(timeout: 20),
            "«Об этом приложении» never opened"
        )
        Thread.sleep(forTimeInterval: settleTimeout)
        capture(app, named: "settings-about")
    }

    // MARK: Steps

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "settings") + [UITestLaunchArguments.resetSettings]
        app.launchForTesting()
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        write(screenshot, named: name)
    }

    @MainActor
    private func write(_ screenshot: XCUIScreenshot, named name: String) {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/settings-redesign", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")

        // The runner reports the canvas at 2× (3840 × 2160). The deliverable is a 1920 × 1080 frame, so it is
        // rendered once at scale 1 instead of leaving a doubled file that every reader would have to shrink.
        let size = CGSize(width: 1920, height: 1080)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            screenshot.image.draw(in: CGRect(origin: .zero, size: size))
        }
        if let data = image.pngData() {
            try? data.write(to: url)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        print(
            "SETTINGS-SHOT \(url.path) \(formatter.string(from: Date()))"
                + " size=\(Int(image.size.width * image.scale))x\(Int(image.size.height * image.scale))"
        )
    }
}
