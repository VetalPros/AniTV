import XCTest

/// Proof of the native collection menu behind «В коллекцию».
///
/// The button opens the system popup on Select (no hold), the popup offers the five statuses and,
/// only while the release is in a collection, «Убрать из коллекций». Choosing a row applies it at
/// once; the original state is restored in a `defer` because the account is touched.
final class DetailCollectionMenuUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.5
    private let menuTimeout: TimeInterval = 12

    /// Statuses in the order the menu draws them, with the Russian and English labels the system
    /// popup can show. The identifier is preferred; the labels are the fallback when the system menu
    /// does not carry SwiftUI identifiers.
    private let statuses: [(id: String, labels: [String])] = [
        ("PLANNED", ["Запланировано", "Planned"]),
        ("WATCHED", ["Просмотрено", "Watched"]),
        ("WATCHING", ["Смотрю", "Watching"]),
        ("POSTPONED", ["Отложено", "Postponed"]),
        ("ABANDONED", ["Брошено", "Dropped"]),
    ]
    private let removeLabels = ["Убрать из коллекций", "Remove from collections"]

    @MainActor
    func testCollectionMenuListsStatusesAndAppliesChoice() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the collection menu needs one.")
        }

        openFirstRelease(in: app)

        let original = collectionValue(in: app)
        defer { restoreCollection(original, in: app) }

        XCTAssertTrue(openMenu(in: app), "«В коллекцию» did not open the native menu")
        // Let the popup finish its fade-in before the capture.
        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "detail-collection-menu")

        for status in statuses {
            XCTAssertTrue(
                menuItem(status, in: app).exists,
                "The menu has no «\(status.id)» row"
            )
        }
        // «Убрать» is offered only while the release is in a collection.
        if original == nil {
            XCTAssertFalse(removeItem(in: app).exists, "«Убрать» is offered for a release in no collection")
        }

        let target = original == statuses[2].labels[0] || original == statuses[2].labels[1]
            ? statuses[0]
            : statuses[2]
        XCTAssertTrue(choose(target, in: app), "The menu did not accept «\(target.id)»")
        XCTAssertEqual(
            collectionValue(in: app),
            target.labels[0],
            "The button does not show the status that was just chosen"
        )

        XCTAssertTrue(openMenu(in: app), "The menu did not reopen")
        XCTAssertTrue(removeItem(in: app).exists, "«Убрать» is missing for a release in a collection")
        XCTAssertTrue(
            isMarked(target, in: app),
            "The menu does not mark the current status «\(target.id)»"
        )
        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "detail-collection-menu-marked")

        XCTAssertTrue(chooseRemove(in: app), "The menu did not remove the release from its collections")
        XCTAssertTrue(
            (collectionValue(in: app) ?? "").isEmpty,
            "The button still names a collection after removal"
        )
    }

    // MARK: Steps

    /// Opens the first poster of the feed and waits for its detail screen to take focus.
    @MainActor
    private func openFirstRelease(in app: XCUIApplication) {
        let posterCards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
        XCTAssertTrue(
            posterCards.firstMatch.waitForExistence(timeout: feedTimeout),
            "The latest releases feed exposed no poster card"
        )
        XCTAssertTrue(ShellNavigator.focus("latest.posterCard", in: app), "Focus never reached a poster card")

        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            element(identifier: "detail.screen", in: app).waitForExistence(timeout: screenTimeout),
            "The poster card did not open the detail screen"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(
                    NSPredicate(
                        format: "hasFocus == 1 AND identifier IN %@",
                        ["detail.playButton", "detail.resumeButton"]
                    )
                )
                .firstMatch.waitForExistence(timeout: screenTimeout),
            "The hero actions never took focus"
        )
    }

    /// Walks Right from the hero actions onto «В коллекцию», stopping as soon as it is focused.
    @MainActor
    private func focusCollectionButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 3 {
            if collectionHasFocus(in: app) {
                return true
            }
            for _ in 0 ..< 4 {
                if collectionHasFocus(in: app) {
                    return true
                }
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return collectionHasFocus(in: app)
    }

    /// The Menu's focusable element is reported as an anonymous container around its label, so the
    /// geometry of the identified button is what proves it holds focus.
    @MainActor
    private func collectionHasFocus(in app: XCUIApplication) -> Bool {
        let button = element(identifier: "detail.collectionButton", in: app)
        guard button.exists, button.hasFocus else {
            let focused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
            guard button.exists, focused.exists else { return false }
            return focused.frame.intersects(button.frame)
        }
        return true
    }

    @MainActor
    private func openMenu(in app: XCUIApplication) -> Bool {
        guard focusCollectionButton(in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.until(menuTimeout) { menuIsOpen(in: app) }
    }

    @MainActor
    private func menuIsOpen(in app: XCUIApplication) -> Bool {
        statuses.contains { menuItem($0, in: app).exists }
    }

    /// Chooses one status row and waits for the menu to close.
    @MainActor
    private func choose(_ status: (id: String, labels: [String]), in app: XCUIApplication) -> Bool {
        guard menuItem(status, in: app).waitForExistence(timeout: menuTimeout) else { return false }
        return select(row: "collectionMenu.option.\(status.id)", in: app)
    }

    @MainActor
    private func chooseRemove(in app: XCUIApplication) -> Bool {
        guard removeItem(in: app).waitForExistence(timeout: menuTimeout) else { return false }
        return select(row: "collectionMenu.remove", in: app)
    }

    /// Focuses the menu cell that carries `identifier`, presses Select and waits for the popup to go.
    ///
    /// The system popup wraps every SwiftUI row in a `UICollectionViewCell`; the cell, not the row
    /// view, is what the focus engine drives, so the walk is done over cells.
    @MainActor
    private func select(row identifier: String, in app: XCUIApplication) -> Bool {
        let cell = app.collectionViews
            .containing(.any, identifier: identifier)
            .firstMatch
            .cells
            .containing(.any, identifier: identifier)
            .firstMatch
        // The popup opens on its first row; walk Down until the wanted one holds focus.
        guard cell.waitForExistence(timeout: menuTimeout) else { return false }
        // The popup opens on the row that is marked — the current status — so the walk first clamps
        // to the top and then steps Down to the wanted row by its position in the menu.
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
        // The rows of the system popup can stay in the accessibility tree for a moment after it closes, so the
        // press is what this returns; each caller proves the outcome on the button and on the menu's mark.
        _ = UITestWait.until(menuTimeout) { !menuIsOpen(in: app) }
        Thread.sleep(forTimeInterval: settleTimeout)
        return true
    }

    /// Position of a menu row, counting from the first status; «Убрать» is the last row.
    private func menuIndex(of identifier: String) -> Int {
        guard let index = statuses.firstIndex(where: { identifier == "collectionMenu.option.\($0.id)" }) else {
            return statuses.count
        }
        return index
    }

    /// Opens the menu and reads which row carries the checkmark: the selected row draws a system
    /// checkmark image instead of the plain text of the others.
    @MainActor
    private func isMarked(_ status: (id: String, labels: [String]), in app: XCUIApplication) -> Bool {
        let item = menuItem(status, in: app)
        guard item.exists else { return false }
        if (item.value as? String) == "Выбрано" || item.isSelected {
            return true
        }
        return item.descendants(matching: .image).firstMatch.exists
    }

    @MainActor
    private func restoreCollection(_ original: String?, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists else { return }
        let current = collectionValue(in: app)
        if (current ?? "") == (original ?? "") {
            return
        }
        guard openMenu(in: app) else { return }
        if let original, let status = statuses.first(where: { $0.labels.contains(original) }) {
            _ = choose(status, in: app)
        } else {
            _ = chooseRemove(in: app)
        }
        Thread.sleep(forTimeInterval: 1.5)
    }

    // MARK: Queries

    /// Current collection name published as the button's accessibility value; `nil` when it is in none.
    @MainActor
    private func collectionValue(in app: XCUIApplication) -> String? {
        guard let value = element(identifier: "detail.collectionButton", in: app).value as? String,
              !value.isEmpty else { return nil }
        return value
    }

    @MainActor
    private func menuItem(
        _ status: (id: String, labels: [String]),
        in app: XCUIApplication
    ) -> XCUIElement {
        let byIdentifier = element(identifier: "collectionMenu.option.\(status.id)", in: app)
        if byIdentifier.exists {
            return byIdentifier
        }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", status.labels))
            .firstMatch
    }

    @MainActor
    private func removeItem(in app: XCUIApplication) -> XCUIElement {
        let byIdentifier = element(identifier: "collectionMenu.remove", in: app)
        if byIdentifier.exists {
            return byIdentifier
        }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", removeLabels))
            .firstMatch
    }

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
