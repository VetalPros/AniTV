import XCTest

/// Drives the native collection menu behind «В коллекцию»: opens the system popup, walks to a row and presses
/// Select.
///
/// The popup is a `UIMenu`, so its cells are driven by the focus engine and are reported as
/// `UICollectionViewCell`s rather than as the SwiftUI rows; that plumbing is the same in every test that touches
/// a collection, so it lives here instead of being copied per test case.
@MainActor
struct CollectionMenuDriver {
    /// The five rows in the order the popup draws them, with the identifier each row carries and the labels the
    /// button's accessibility value can show for it in either language.
    static let statuses: [(id: String, labels: [String])] = [
        ("PLANNED", ["Запланировано", "Planned"]),
        ("WATCHED", ["Просмотрено", "Watched"]),
        ("WATCHING", ["Смотрю", "Watching"]),
        ("POSTPONED", ["Отложено", "Postponed"]),
        ("ABANDONED", ["Брошено", "Dropped"]),
    ]

    /// The row that removes the release from every collection.
    static let removeIdentifier = "collectionMenu.remove"

    private let menuTimeout: TimeInterval = 12
    private let settleTimeout: TimeInterval = 0.5

    /// Opens the menu and chooses a status row (`PLANNED`, …) or `remove`.
    func choose(_ identifier: String, in app: XCUIApplication) -> Bool {
        guard open(in: app) else { return false }
        return select(row: rowIdentifier(identifier), in: app)
    }

    /// Focuses «В коллекцию» and opens the popup.
    func open(in app: XCUIApplication) -> Bool {
        guard focusButton(in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.until(menuTimeout) { isOpen(in: app) }
    }

    /// Whether one of the popup's rows is on screen.
    func isOpen(in app: XCUIApplication) -> Bool {
        Self.statuses.contains { item($0, in: app).exists }
    }

    /// Whether the popup closed and the button shows `status`; `nil` for «not in a collection».
    func buttonValue(in app: XCUIApplication) -> String? {
        let button = element("detail.collectionButton", in: app)
        guard button.exists, let value = button.value as? String, !value.isEmpty else {
            return nil
        }
        return value
    }

    // MARK: Steps

    /// Walks Right from the hero actions onto «В коллекцию», stopping as soon as it is focused.
    private func focusButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 3 {
            if buttonHasFocus(in: app) {
                return true
            }
            for _ in 0 ..< 4 {
                if buttonHasFocus(in: app) {
                    return true
                }
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return buttonHasFocus(in: app)
    }

    /// The Menu's focusable element is reported as an anonymous container around its label, so the geometry of
    /// the identified button is what proves it holds focus.
    private func buttonHasFocus(in app: XCUIApplication) -> Bool {
        let button = element("detail.collectionButton", in: app)
        guard button.exists, button.hasFocus else {
            let focused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
            guard button.exists, focused.exists else { return false }
            return focused.frame.intersects(button.frame)
        }
        return true
    }

    /// Focuses the popup cell that carries `identifier` and presses Select.
    ///
    /// The rows can linger in the accessibility tree for a moment after the popup closes, so the press is what
    /// this returns; the caller proves the outcome on the button and on the rail.
    private func select(row identifier: String, in app: XCUIApplication) -> Bool {
        let cell = app.collectionViews
            .containing(.any, identifier: identifier)
            .firstMatch
            .cells
            .containing(.any, identifier: identifier)
            .firstMatch
        guard cell.waitForExistence(timeout: menuTimeout) else { return false }
        // The popup opens on the row that is marked — the current status — so the walk clamps to the top and
        // then steps Down to the wanted row by its position in the menu.
        for _ in 0 ..< 8 {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        for _ in 0 ..< menuIndex(of: identifier) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard cell.hasFocus else { return false }
        XCUIRemote.shared.press(.select)
        _ = UITestWait.until(menuTimeout) { !isOpen(in: app) }
        Thread.sleep(forTimeInterval: settleTimeout)
        return true
    }

    /// Identifier of a menu row: a status identifier or the removal row.
    private func rowIdentifier(_ identifier: String) -> String {
        identifier == "remove" ? Self.removeIdentifier : "collectionMenu.option.\(identifier)"
    }

    /// Position of a menu row, counting from the first status; «Убрать» is the last row.
    private func menuIndex(of identifier: String) -> Int {
        guard let index = Self.statuses.firstIndex(where: { identifier == "collectionMenu.option.\($0.id)" }) else {
            return Self.statuses.count
        }
        return index
    }

    // MARK: Queries

    private func item(_ status: (id: String, labels: [String]), in app: XCUIApplication) -> XCUIElement {
        let byIdentifier = element("collectionMenu.option.\(status.id)", in: app)
        if byIdentifier.exists {
            return byIdentifier
        }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", status.labels))
            .firstMatch
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
