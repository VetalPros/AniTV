import XCTest

/// Proof that the seeded «Продолжить просмотр» fixtures are guests: they exist only in the launch that asks for
/// them, they are removed on the next ordinary launch, and the sweep that removes them matches its own episode
/// ids rather than the release alias, so a real position on the same title survives.
final class LibraryFixtureIsolationUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    private let settleTimeout: TimeInterval = 5

    private let fixturePrefixes = ["Блич", "Хантер х Хантер", "Герб демонов"]

    /// The sweep's own rule, checked on a value in memory through the app's hidden probe: one fixture and one
    /// record a real session would have written for the same title must leave exactly one behind.
    @MainActor
    func testSweepKeepsAForeignRecordOnTheSameTitle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.signedOut, UITestLaunchArguments.libraryProbe]
        app.launchForTesting()

        let probe = app.descendants(matching: .any)["library.fixtureSweep"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: loadTimeout), "The fixture sweep exposes no probe")
        let value = (probe.value as? String) ?? ""
        print("Fixture sweep — \(value)")
        XCTAssertEqual(
            value,
            "2->1",
            "The sweep did not keep the record with a different episode id: it answered \(value)"
        )
    }

    /// The owner's complaint: the seeded cards were still in the history after the tests were over. A launch
    /// without the argument must leave none of them.
    @MainActor
    func testFixturesDoNotOutliveTheSeededLaunch() {
        continueAfterFailure = false

        let seeded = XCUIApplication()
        launch(seeded, seeded: true)
        XCTAssertTrue(
            seeded.descendants(matching: .any)["library.rail.continue"].firstMatch
                .waitForExistence(timeout: loadTimeout),
            "The seeded launch showed no history rail"
        )
        for prefix in fixturePrefixes {
            XCTAssertTrue(
                card(labelledPrefix: prefix, in: seeded).waitForExistence(timeout: loadTimeout),
                "The seeded launch did not show the fixture «\(prefix)»"
            )
        }
        attach(seeded, named: "library-fixtures-seeded")
        seeded.terminate()

        let ordinary = XCUIApplication()
        launch(ordinary, seeded: false)
        XCTAssertTrue(
            ordinary.descendants(matching: .any)["library.screen"].firstMatch
                .waitForExistence(timeout: loadTimeout),
            "«Медиатека» never came up on the ordinary launch"
        )
        // The rail loads after the sweep; give it the time a request needs before calling the fixtures gone.
        Thread.sleep(forTimeInterval: settleTimeout)
        for prefix in fixturePrefixes {
            XCTAssertFalse(
                card(labelledPrefix: prefix, in: ordinary).waitForExistence(timeout: 3),
                "The fixture «\(prefix)» survived an ordinary launch"
            )
        }
        // The section still answers — an empty history or the real positions that were there before — so the
        // assertion above cannot pass because the screen never loaded.
        XCTAssertTrue(
            ordinary.descendants(matching: .any)["library.rail.continue"].firstMatch.exists
                || ordinary.descendants(matching: .any)["library.empty"].firstMatch.exists,
            "The history rail never settled after the ordinary launch"
        )
        attach(ordinary, named: "library-fixtures-swept")
        ordinary.terminate()
    }

    // MARK: Steps

    @MainActor
    private func launch(_ app: XCUIApplication, seeded: Bool) {
        app.launchArguments = UITestLaunchArguments.opening(section: "library")
            + [UITestLaunchArguments.signedOut]
            + (seeded ? [UITestLaunchArguments.seedProgress] : [])
        app.launchForTesting()
    }

    /// A card of «Продолжить просмотр» whose accessibility label starts with `prefix` — the release's title.
    @MainActor
    private func card(labelledPrefix prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "identifier == %@ AND label BEGINSWITH %@",
                    "library.continueCard",
                    prefix
                )
            )
            .firstMatch
    }

    @MainActor
    private func attach(_: XCUIApplication, named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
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
