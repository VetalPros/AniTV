import XCTest

/// The collection popup of the detail screen: reading its state and walking its rows with verified presses.
///
/// The popup is a system surface driven by the focus engine, and the simulator's remote channel drops
/// presses, so a blind count of them lands wherever the drops leave it — that is how «Смотрю» once
/// ended up on «Запланировано». Every press here is checked against the row that actually holds focus
/// before the next one, and a press that changed nothing is repeated a bounded number of times.
extension ReadmeShotsUITests {
    /// Opens the popup with Select and waits for its rows to appear.
    @MainActor
    func openCollectionMenu(in app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.select)
        return UITestWait.until(12) { menuIsOpen(in: app) }
    }

    /// Current collection as published by the button's accessibility value; `nil` when it is in none.
    @MainActor
    func collectionValue(in app: XCUIApplication) -> String? {
        guard let value = element("detail.collectionButton", in: app).value as? String, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Focuses a menu cell by walking the popup from its top, then selects it and waits for it to close.
    ///
    /// When the row cannot be reached, the failure names the row and whatever holds focus instead, so a
    /// dropped press is reported as a dropped press and not as "the menu did not accept" the status.
    @MainActor
    func choose(row identifier: String, in app: XCUIApplication) -> Bool {
        let row = menuRowIdentifier(identifier)
        let cell = menuCell(row, in: app)
        guard cell.waitForExistence(timeout: 12) else {
            XCTFail("The collection menu has no «\(row)» row")
            return false
        }
        guard focusMenuRow(row, in: app) else {
            XCTFail(
                "The collection menu never put focus on «\(row)»: focus is on "
                    + "\(focusedMenuRow(in: app) ?? "no menu row")"
            )
            return false
        }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        return UITestWait.until(12) { !menuIsOpen(in: app) }
    }

    /// Puts focus on the menu row carrying `identifier`, verifying every press.
    ///
    /// The popup opens on the row that is marked, so the walk first clamps to the first row with Up and
    /// then steps Down by the row's position in the menu, retrying each press that did not move focus.
    @MainActor
    private func focusMenuRow(_ identifier: String, in app: XCUIApplication) -> Bool {
        let firstRow = "collectionMenu.option.\(collectionRows[0])"
        for _ in 0 ..< pressAttempts * 4 where focusedMenuRow(in: app) != firstRow {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard focusedMenuRow(in: app) == firstRow else { return false }

        let order = menuRowOrder(in: app)
        guard let target = order.firstIndex(of: identifier) else { return false }
        var position = 0
        for _ in 0 ..< order.count * pressAttempts where position < target {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
            guard let focused = focusedMenuRow(in: app) else { continue }
            position = order.firstIndex(of: focused) ?? position
        }
        return focusedMenuRow(in: app) == identifier
    }

    /// Full accessibility identifier of a menu row, from either a status name or the removal row.
    private func menuRowIdentifier(_ identifier: String) -> String {
        identifier.hasPrefix("collectionMenu.") ? identifier : "collectionMenu.option.\(identifier)"
    }

    /// The menu rows on screen, in the order they are drawn: the statuses, then «Убрать» when it exists.
    @MainActor
    private func menuRowOrder(in app: XCUIApplication) -> [String] {
        var order = collectionRows
            .map { "collectionMenu.option.\($0)" }
            .filter { menuCell($0, in: app).exists }
        if menuCell("collectionMenu.remove", in: app).exists {
            order.append("collectionMenu.remove")
        }
        return order
    }

    /// The menu row that currently holds focus, or `nil` when none of them does.
    @MainActor
    private func focusedMenuRow(in app: XCUIApplication) -> String? {
        let identifiers = collectionRows.map { "collectionMenu.option.\($0)" } + ["collectionMenu.remove"]
        return identifiers.first { menuCell($0, in: app).hasFocus }
    }

    /// The system popup wraps every SwiftUI row in a collection cell; the cell is what the focus engine
    /// drives, so a row is addressed through it.
    @MainActor
    private func menuCell(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.collectionViews
            .containing(.any, identifier: identifier).firstMatch
            .cells.containing(.any, identifier: identifier).firstMatch
    }

    @MainActor
    private func menuIsOpen(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", collectionRows.map { "collectionMenu.option.\($0)" }))
            .firstMatch.exists
    }
}
