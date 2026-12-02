import XCTest

/// The rail geometry the owner asked for after watching the build on his television: a section header the focused
/// poster cannot reach, and neighbours the platform's lift cannot cover.
///
/// The test measures the running app rather than restating the tokens: the rail title's frame, the focused card's
/// frame and its neighbour's, printed for the report and asserted as layout relationships. «Главная» is visited
/// at 100 %, 130 % (the shipped default) and 150 %; «Расписание» at the default, because it reuses ``HomeRail``.
/// Each visit writes a PNG to `.build/shots/` so the lead can check the numbers against the picture.
final class RailGeometryUITests: XCTestCase {
    private let loadTimeout: TimeInterval = 60
    /// Long enough for the platform's lift to finish before a frame is read.
    private let settle: TimeInterval = 1.5
    /// The three scales the owner asked to see, and the tile width each of them draws.
    private let scales: [(percent: Int, width: CGFloat)] = [(100, 244), (130, 317), (150, 366)]

    /// A focused poster never reaches the header above it, and never covers the poster beside it.
    @MainActor
    func testHomeRailFocusStaysClearOfHeaderAndNeighbours() throws {
        continueAfterFailure = false

        for scale in scales {
            let app = launchAtPosterScale(scale.percent)
            XCTAssertTrue(
                app.descendants(matching: .any)["home.rail.latest"].firstMatch
                    .waitForExistence(timeout: loadTimeout),
                "The «Самое актуальное» rail never appeared at \(scale.percent) %"
            )
            XCTAssertTrue(
                focusFirstCard("latest.posterCard", in: app),
                "Focus never settled on the first card at \(scale.percent) %"
            )
            Thread.sleep(forTimeInterval: settle)

            let title = app.descendants(matching: .any)["home.rail.latest.title"].firstMatch
            XCTAssertTrue(title.exists, "The rail exposes no title at \(scale.percent) %")
            let focused = try XCTUnwrap(focusedCard(in: app), "No card holds focus at \(scale.percent) %")
            let cards = app.descendants(matching: .any).matching(identifier: "latest.posterCard")
            XCTAssertGreaterThan(cards.count, 1, "The rail needs a neighbour at \(scale.percent) %")
            let neighbour = cards.element(boundBy: 1)

            let geometry = report(
                Measurement(
                    screenName: "home",
                    scale: scale.percent,
                    tileWidth: scale.width,
                    screen: app.windows.firstMatch.frame,
                    rail: app.descendants(matching: .any)["home.rail.latest"].firstMatch.frame,
                    header: title.frame,
                    cards: (0 ..< min(cards.count, 7)).map { cards.element(boundBy: $0).frame },
                    focused: focused.frame
                )
            )

            XCTAssertGreaterThan(
                focused.frame.minY,
                title.frame.maxY,
                "At \(scale.percent) % the focused poster reaches the header: card top \(focused.frame.minY),"
                    + " header bottom \(title.frame.maxY)"
            )
            XCTAssertLessThan(
                focused.frame.maxX,
                neighbour.frame.minX,
                "At \(scale.percent) % the focused poster covers its neighbour: focused right \(focused.frame.maxX),"
                    + " neighbour left \(neighbour.frame.minX)"
            )
            if scale.percent == 130 {
                XCTAssertGreaterThanOrEqual(
                    geometry.fullPosters,
                    4,
                    "The shipped 130 % default must still show four full posters inside the \(geometry.rightEdge) pt"
                        + " the shell leaves; it showed \(geometry.fullPosters)"
                )
            }
            capture(app, named: "rail-geometry-home-\(scale.percent)-focused")
        }
    }

    /// The week reuses ``HomeRail``, so a weekday header and its posters get the same checks at the default scale.
    @MainActor
    func testScheduleRailKeepsTheSameClearanceAtTheDefaultScale() throws {
        continueAfterFailure = false
        let app = launchAtPosterScale(nil)

        XCTAssertTrue(
            ShellNavigator.open(.schedule, in: app, timeout: loadTimeout),
            "The sidebar never reached «Расписание»"
        )
        let rail = app.descendants(matching: .any)["schedule.rail.day1"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The first weekday rail never appeared")
        let title = app.descendants(matching: .any)["schedule.rail.day1.title"].firstMatch
        XCTAssertTrue(title.exists, "The weekday rail exposes no header")
        XCTAssertTrue(focusFirstCard("schedule.posterCard", in: app), "Focus never settled on a «Расписание» card")
        Thread.sleep(forTimeInterval: settle)

        let focused = try XCTUnwrap(focusedCard(in: app), "No schedule card holds focus")
        let cards = app.descendants(matching: .any).matching(identifier: "schedule.posterCard")
        _ = report(
            Measurement(
                screenName: "schedule",
                scale: 130,
                tileWidth: 317,
                screen: app.windows.firstMatch.frame,
                rail: rail.frame,
                header: title.frame,
                cards: (0 ..< min(cards.count, 7)).map { cards.element(boundBy: $0).frame },
                focused: focused.frame
            )
        )

        XCTAssertGreaterThan(
            focused.frame.minY,
            title.frame.maxY,
            "On «Расписание» the focused poster reaches the weekday header: card top \(focused.frame.minY),"
                + " header bottom \(title.frame.maxY)"
        )
        // The day rails stack vertically, so the query holds every weekday's cards: keep the focused card's row.
        let row = (0 ..< cards.count)
            .map { cards.element(boundBy: $0).frame }
            .filter { abs($0.midY - focused.frame.midY) < 2 }
        if let neighbour = row.first(where: { $0.minX >= focused.frame.maxX - 1 }) {
            XCTAssertLessThan(
                focused.frame.maxX,
                neighbour.minX,
                "On «Расписание» the focused poster covers its neighbour"
            )
        }
        capture(app, named: "rail-geometry-schedule-130-focused")
    }

    /// The arrow tile at the end of «Ожидается сегодня» must occupy the poster's box: focusing it must not move
    /// the rail or the panel under it. The test reads the rail's top edge with a poster focused and again with
    /// the arrow focused, prints both in points and keeps a PNG of each state.
    @MainActor
    func testExpectedRailTopEdgeDoesNotMoveWhenTheArrowTakesFocus() {
        continueAfterFailure = false
        let homeProbe = "-uiTestingHomeProbe"
        let app = XCUIApplication()
        app.launchArguments = [homeProbe]
        app.launchForTesting()

        let rail = app.descendants(matching: .any)["home.rail.expected"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: loadTimeout), "The «Ожидается сегодня» rail never appeared")

        var posterFocused = false
        for step in 0 ..< 20 where !posterFocused {
            posterFocused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1 AND identifier == 'home.expectedCard'"))
                .firstMatch.exists
            if !posterFocused {
                // Right leaves the sidebar for the first rail; Down walks to the next rail.
                XCUIRemote.shared.press(step.isMultiple(of: 2) ? .right : .down)
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        XCTAssertTrue(posterFocused, "Focus never reached a poster of «Ожидается сегодня»")
        Thread.sleep(forTimeInterval: settle)

        let posterFocusedRail = rail.frame
        let focusedPoster = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == 'home.expectedCard'"))
            .firstMatch
        print(
            "EXPECTED-RAIL-TOP poster top=\(posterFocusedRail.minY) rail=\(posterFocusedRail)"
                + " card=\(focusedPoster.frame)"
        )
        capture(app, named: "expected-rail-poster-focused")

        let tile = app.descendants(matching: .any)["home.openScheduleTile"].firstMatch
        for _ in 0 ..< 40 {
            if tile.exists, tile.hasFocus {
                break
            }
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(tile.exists, "The «Открыть полное расписание» tile never appeared")
        XCTAssertTrue(tile.hasFocus, "Focus never reached the «Открыть полное расписание» tile")
        Thread.sleep(forTimeInterval: settle)

        let tileFocusedRail = rail.frame
        print(
            "EXPECTED-RAIL-TOP arrow top=\(tileFocusedRail.minY) rail=\(tileFocusedRail)"
                + " tile=\(tile.frame)"
        )
        capture(app, named: "expected-rail-arrow-focused")

        XCTAssertEqual(
            tileFocusedRail.minY,
            posterFocusedRail.minY,
            accuracy: 0.5,
            "Focusing the arrow tile moved the rail's top edge from \(posterFocusedRail.minY)"
                + " to \(tileFocusedRail.minY)"
        )
        XCTAssertEqual(
            tileFocusedRail.height,
            posterFocusedRail.height,
            accuracy: 0.5,
            "Focusing the arrow tile changed the rail's height from \(posterFocusedRail.height)"
                + " to \(tileFocusedRail.height)"
        )
    }

    // MARK: Scale

    /// Launches the app with the shipped settings, picks `scale` in «Настройки» and leaves it on «Главная».
    ///
    /// - Parameter scale: Poster size to select, or `nil` to keep the shipped default.
    @MainActor
    private func launchAtPosterScale(_ scale: Int?) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.resetSettings]
        app.launchForTesting()
        guard let scale else { return app }

        XCTAssertTrue(ShellNavigator.open(.settings, in: app), "The sidebar never reached «Настройки»")
        XCTAssertTrue(selectPosterScale(scale, in: app), "The remote never reached the \(scale) % chip")
        XCTAssertTrue(
            ShellNavigator.open(.home, in: app),
            "«Главная» was not reachable after choosing \(scale) %"
        )
        return app
    }

    /// Focuses the chip for `percent` on the settings screen and selects it.
    ///
    /// The chips are the last row: Left/Right reaches the wanted step, compared by frame, because the focus engine
    /// lands on whichever chip sits under the switch above rather than on the first one.
    @MainActor
    private func selectPosterScale(_ percent: Int, in app: XCUIApplication) -> Bool {
        let target = app.descendants(matching: .any)
            .matching(identifier: "settings.posterScale.\(percent)").firstMatch
        guard target.waitForExistence(timeout: 20) else { return false }

        // Leave the panel if focus is still on the sidebar row; on the switches this does nothing.
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0 ..< 8 where !anyChipIsFocused(in: app) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        for _ in 0 ..< 12 {
            if target.hasFocus {
                break
            }
            let focused = app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == 1")).firstMatch
            guard focused.exists, anyChipIsFocused(in: app) else { return false }
            XCUIRemote.shared.press(focused.frame.midX <= target.frame.midX ? .right : .left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        guard target.hasFocus else { return false }
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 0.6)
        return true
    }

    @MainActor
    private func anyChipIsFocused(in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier BEGINSWITH 'settings.posterScale.'"))
            .firstMatch.exists
    }

    // MARK: Focus

    /// Puts focus on the leftmost card of the rail, so every frame is the same tile.
    @MainActor
    private func focusFirstCard(_ identifier: String, in app: XCUIApplication) -> Bool {
        guard ShellNavigator.focus(identifier, in: app) else { return false }
        let cards = app.descendants(matching: .any).matching(identifier: identifier)
        for _ in 0 ..< 10 {
            guard let focused = focusedCard(in: app) else { return false }
            if abs(focused.frame.minX - cards.element(boundBy: 0).frame.minX) < 2 {
                return true
            }
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return false
    }

    @MainActor
    private func focusedCard(in app: XCUIApplication) -> XCUIElement? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "hasFocus == 1 AND identifier IN %@",
                ["latest.posterCard", "schedule.posterCard"]
            ))
            .firstMatch
        return element.exists ? element : nil
    }

    // MARK: Reporting

    /// One measurement of a rail: what the assertions compare, and enough to count the posters that fit.
    ///
    /// XCUITest inflates a card's accessibility frame by the focus chrome (~5 %), but symmetrically: the tile's
    /// centre is exact, so the layout position of every card is `midX ± tileWidth / 2`.
    private struct Measurement {
        let screenName: String
        let scale: Int
        let tileWidth: CGFloat
        let screen: CGRect
        let rail: CGRect
        let header: CGRect
        let cards: [CGRect]
        let focused: CGRect
    }

    /// Prints the measurement and how many posters the visible width holds, so the report can quote points
    /// instead of impressions.
    ///
    /// Only the focused card's row counts: «Расписание» stacks its day rails vertically and the card query spans
    /// all of them.
    @discardableResult
    private func report(_ measurement: Measurement) -> (fullPosters: Int, rightEdge: CGFloat) {
        let rightEdge = min(measurement.screen.maxX, measurement.rail.maxX)
        let row = measurement.cards.filter { abs($0.midY - measurement.focused.midY) < 2 }
        let lefts = row.map { $0.midX - measurement.tileWidth / 2 }
        let full = lefts.filter { $0 + measurement.tileWidth <= rightEdge }.count
        let partial = lefts.first { $0 + measurement.tileWidth > rightEdge }
        let visiblePart = partial.map { max(0, rightEdge - $0) }
        let header = measurement.header
        let focused = measurement.focused
        print(
            "RAIL-GEOMETRY \(measurement.screenName) scale=\(measurement.scale)"
                + " screen=\(measurement.screen) rail=\(measurement.rail)"
                + " header=[\(header.minX),\(header.minY)]–[\(header.maxX),\(header.maxY)]"
                + " focused=[\(focused.minX),\(focused.minY)]–[\(focused.maxX),\(focused.maxY)]"
                + " fullPosters=\(full) partial="
                + (visiblePart.map { String(format: "%.1f", $0) } ?? "none")
                + " rightEdge=\(rightEdge)"
        )
        for (index, left) in lefts.enumerated() {
            print(
                "RAIL-GEOMETRY \(measurement.screenName) scale=\(measurement.scale) card\(index)="
                    + String(
                        format: "x %.1f … %.1f (mid %.1f)",
                        left,
                        left + measurement.tileWidth,
                        row[index].midX
                    )
                    + " measured=\(row[index])"
            )
        }
        return (full, rightEdge)
    }

    // MARK: Capture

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
        let directory = repository.appendingPathComponent(".build/shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
