import XCTest

/// The two levels of «Настройки» as the remote sees them: the four section rows of the root, and the rows of an
/// open section. Every settings suite walks the same column, so the walk lives here.
///
/// The screen is launched with `-uiTestingSection settings`, which puts focus on the first row of the right
/// column through the page's `defaultFocus`. Direction is worked out from the row that holds focus, never from
/// a fixed number of presses: a launch may leave focus in the sidebar, and returning from a section leaves it
/// on the row that opened it.
@MainActor
enum SettingsNavigator {
    /// Root rows, in the order focus reaches them.
    static let sections = [
        "settings.section.playback",
        "settings.section.sync",
        "settings.section.appearance",
        "settings.section.about",
    ]

    /// The row that proves a section is open, by the first identifier its page draws.
    private static let markers = [
        "settings.openings",
        "settings.progressSync",
        "settings.posterScale.row",
        "settings.about.version",
    ]

    private static let settleTimeout: TimeInterval = 0.4

    /// Waits for the root and proves that a section row, not the sidebar, holds the remote.
    static func openRoot(in app: XCUIApplication, timeout: TimeInterval = 30) -> Bool {
        guard element("settings.screen", in: app).waitForExistence(timeout: timeout),
              element(sections[0], in: app).waitForExistence(timeout: timeout) else { return false }
        if anySectionRowHasFocus(in: app) {
            return true
        }

        // A launch that opens the section directly may leave focus in the sidebar: Right is what hands the
        // remote to the content column. On the rows themselves it changes nothing.
        XCUIRemote.shared.press(.right)
        return UITestWait.until(8) { anySectionRowHasFocus(in: app) }
    }

    /// Opens the section at `index` of ``sections`` from the root and waits for its first row.
    static func open(_ index: Int, in app: XCUIApplication, timeout: TimeInterval = 30) -> Bool {
        guard sections.indices.contains(index), openRoot(in: app, timeout: timeout), moveFocus(
            to: sections[index],
            in: app
        ) else { return false }
        XCUIRemote.shared.press(.select)
        return element(markers[index], in: app).waitForExistence(timeout: timeout)
    }

    /// Presses Menu out of an open section and waits for the root list to be back.
    static func closeSection(in app: XCUIApplication, timeout: TimeInterval = 20) -> Bool {
        XCUIRemote.shared.press(.menu)
        guard element("settings.screen", in: app).waitForExistence(timeout: timeout) else { return false }
        return element(sections[0], in: app).waitForExistence(timeout: timeout)
    }

    /// Moves focus from the section row that holds it to `identifier`, one press per row.
    static func moveFocus(to identifier: String, in app: XCUIApplication) -> Bool {
        guard let target = sections.firstIndex(of: identifier) else { return false }
        for _ in 0 ..< 8 {
            if rowHasFocus(identifier, in: app, timeout: 1) {
                return true
            }
            guard let current = focusedSectionIndex(in: app) else {
                // The section is still animating away: wait for its row to hold the remote again.
                Thread.sleep(forTimeInterval: settleTimeout)
                continue
            }
            XCUIRemote.shared.press(target > current ? .down : .up)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return rowHasFocus(identifier, in: app, timeout: 2)
    }

    static func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    static func rowHasFocus(
        _ identifier: String,
        in app: XCUIApplication,
        timeout: TimeInterval = 5
    ) -> Bool {
        let row = element(identifier, in: app)
        return UITestWait.until(timeout) {
            if row.exists, row.hasFocus {
                return true
            }
            // A Menu's focusable element is reported as an anonymous container around its label: the focused
            // frame is what proves the row holds the remote.
            let focused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
            return row.exists && focused.exists && focused.frame.intersects(row.frame)
        }
    }

    // MARK: Queries

    private static func anySectionRowHasFocus(in app: XCUIApplication) -> Bool {
        focusedSectionIndex(in: app) != nil
    }

    private static func focusedSectionIndex(in app: XCUIApplication) -> Int? {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return nil }
        return sections.firstIndex(of: focused.identifier)
    }
}
