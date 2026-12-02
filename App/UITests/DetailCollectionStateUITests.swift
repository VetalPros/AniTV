import XCTest

/// Proof that the collection entry shows the release's state, like the favourite heart: the status it
/// is in is written on the button and the bookmark is filled, instead of the permanent «В коллекцию».
///
/// The account is touched, so the original state is restored in a `defer`. The capture is also the
/// evidence for the owner's review of the release screen.
final class DetailCollectionStateUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.4
    /// Time the collection request needs before the button reconciles its state.
    private let requestTimeout: TimeInterval = 12

    private let statuses: [(id: String, labels: [String])] = [
        ("PLANNED", ["Запланировано", "Planned"]),
        ("WATCHED", ["Просмотрено", "Watched"]),
        ("WATCHING", ["Смотрю", "Watching"]),
        ("POSTPONED", ["Отложено", "Postponed"]),
        ("ABANDONED", ["Брошено", "Dropped"]),
    ]

    @MainActor
    func testCollectionButtonShowsStatus() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the collection button needs one.")
        }

        openFirstRelease(in: app)

        let original = collectionValue(in: app)
        defer { restoreCollection(original, in: app) }

        let target: (id: String, labels: [String])
        if let original, let current = statuses.first(where: { $0.labels.contains(original) }) {
            target = current
        } else {
            target = statuses[0]
            XCTAssertTrue(openMenu(in: app), "«В коллекцию» did not open the native menu")
            XCTAssertTrue(choose(target, in: app), "The menu did not accept «\(target.id)»")
        }

        let value = collectionValue(in: app)
        print("COLLECTION AX:", element(identifier: "detail.collectionButton", in: app).debugDescription)
        XCTAssertTrue(
            target.labels.contains(value ?? ""),
            "The button does not name the chosen status: «\(value ?? "")»"
        )

        Thread.sleep(forTimeInterval: 1)
        attach(app, named: "release-detail-collection-status")
    }

    // MARK: Navigation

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

    /// Walks Right from the hero actions onto the collection entry, stopping as soon as it is focused.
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

    /// The entry focuses as an anonymous container around its label, so its geometry is the proof.
    @MainActor
    private func collectionHasFocus(in app: XCUIApplication) -> Bool {
        let button = element(identifier: "detail.collectionButton", in: app)
        guard button.exists else { return false }
        if button.hasFocus {
            return true
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        return focused.exists && focused.frame.intersects(button.frame)
    }

    @MainActor
    private func openMenu(in app: XCUIApplication) -> Bool {
        guard focusCollectionButton(in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return element(identifier: "collectionMenu.option.PLANNED", in: app)
            .waitForExistence(timeout: requestTimeout)
    }

    /// Chooses one status row and waits for the entry to name it.
    @MainActor
    private func choose(_ status: (id: String, labels: [String]), in app: XCUIApplication) -> Bool {
        guard select(row: "collectionMenu.option.\(status.id)", in: app) else { return false }
        return UITestWait.until(requestTimeout) {
            status.labels.contains(collectionValue(in: app) ?? "")
        }
    }

    /// Focuses the menu cell that carries `identifier` and presses Select.
    ///
    /// The system popup wraps every SwiftUI row in a `UICollectionViewCell`; the popup opens on the
    /// marked row, so the walk clamps to the top and steps down by the row's position.
    @MainActor
    private func select(row identifier: String, in app: XCUIApplication) -> Bool {
        let cell = app.collectionViews
            .containing(.any, identifier: identifier)
            .firstMatch
            .cells
            .containing(.any, identifier: identifier)
            .firstMatch
        guard cell.waitForExistence(timeout: requestTimeout) else { return false }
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
        Thread.sleep(forTimeInterval: settleTimeout)
        return true
    }

    private func menuIndex(of identifier: String) -> Int {
        guard let index = statuses.firstIndex(where: { identifier == "collectionMenu.option.\($0.id)" }) else {
            return statuses.count
        }
        return index
    }

    @MainActor
    private func restoreCollection(_ original: String?, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists else { return }
        if (collectionValue(in: app) ?? "") == (original ?? "") {
            return
        }
        guard openMenu(in: app) else { return }
        if let original, let status = statuses.first(where: { $0.labels.contains(original) }) {
            _ = choose(status, in: app)
        } else if element(identifier: "collectionMenu.remove", in: app).waitForExistence(timeout: requestTimeout) {
            _ = select(row: "collectionMenu.remove", in: app)
            _ = UITestWait.until(requestTimeout) { collectionValue(in: app) == nil }
        }
        Thread.sleep(forTimeInterval: 1)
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
