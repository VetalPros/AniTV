import XCTest

/// Drives the poster-size menu in «Внешний вид»: opens the system popup from the value row and walks to one of
/// the six sizes.
///
/// The popup is the same `UIMenu` the release screen uses for collections, so its cells are reported the same
/// way (`CollectionMenuDriver`): select on the row opens it, Up clamps to the first size, Down steps to the
/// wanted one. `.contextMenu` was not an option on tvOS — its long hold cannot be synthesised by
/// `XCUIRemote`, which is exactly why the project uses `Menu` instead.
@MainActor
struct PosterScaleMenuDriver {
    /// Every size the menu offers, in the order it draws them.
    static let percentages = [100, 110, 120, 130, 140, 150]

    private let menuTimeout: TimeInterval = 12
    private let settleTimeout: TimeInterval = 0.5

    /// Opens the menu and chooses `percent`.
    func choose(_ percent: Int, in app: XCUIApplication) -> Bool {
        guard open(in: app) else { return false }
        return select(percent, in: app)
    }

    /// Focuses «Размер постеров на главной» and opens the popup.
    func open(in app: XCUIApplication) -> Bool {
        let row = element("settings.posterScale.row", in: app)
        guard row.waitForExistence(timeout: menuTimeout), SettingsNavigator.rowHasFocus(
            "settings.posterScale.row",
            in: app,
            timeout: 8
        ) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.until(menuTimeout) { isOpen(in: app) }
    }

    /// Whether one of the popup's six rows is on screen.
    func isOpen(in app: XCUIApplication) -> Bool {
        Self.percentages.contains { item($0, in: app).exists }
    }

    /// The value shown on the row, e.g. «130 %».
    func value(in app: XCUIApplication) -> String? {
        element("settings.posterScale.row", in: app).value as? String
    }

    // MARK: Steps

    /// Focuses the popup cell for `percent` and presses Select.
    private func select(_ percent: Int, in app: XCUIApplication) -> Bool {
        let identifier = itemIdentifier(percent)
        let cell = app.collectionViews
            .containing(.any, identifier: identifier)
            .firstMatch
            .cells
            .containing(.any, identifier: identifier)
            .firstMatch
        guard cell.waitForExistence(timeout: menuTimeout) else { return false }

        // The popup opens on the size that is marked — the current one — so the walk clamps to the top and
        // then steps Down to the wanted row by its position in the menu.
        for _ in 0 ..< 8 {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        for _ in 0 ..< menuIndex(of: percent) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard cell.hasFocus else { return false }
        XCUIRemote.shared.press(.select)
        _ = UITestWait.until(menuTimeout) { !isOpen(in: app) }
        Thread.sleep(forTimeInterval: settleTimeout)
        return true
    }

    private func itemIdentifier(_ percent: Int) -> String {
        "settings.posterScale.\(percent)"
    }

    private func menuIndex(of percent: Int) -> Int {
        Self.percentages.firstIndex(of: percent) ?? 0
    }

    // MARK: Queries

    private func item(_ percent: Int, in app: XCUIApplication) -> XCUIElement {
        element(itemIdentifier(percent), in: app)
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
