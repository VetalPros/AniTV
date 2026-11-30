import XCTest

/// Menu in the rails below «Самое актуальное», and from deep inside it: the cases the four-card tests cannot
/// reach, reported by the owner after watching the build on his television — the strip beyond the lazy window,
/// the favourites rail, «Ожидается сегодня» and the arrow that ends it.
///
/// Kept out of ``HomeRailBackUITests`` so neither file nor type body outgrows SwiftLint's limits; the helpers
/// they share live in `HomeRailBackUITests+Support.swift`.
@MainActor
extension HomeRailBackUITests {
    /// The owner's second report: from twenty cards away, one Menu press must bring both the strip and the focus
    /// back to the first poster. The four-card test in ``HomeRailBackUITests`` stops while the first card is still
    /// built; this walk crosses the feed's first page (the model appends at card 20) and leaves the lazy window
    /// far behind.
    func testMenuFromTwentyCardsAwayReturnsToTheFirstCard() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let start = (frame: first.frame, label: first.label)

        var reached = start
        var walked: [CGRect] = []
        for step in 1 ... 20 {
            guard let moved = pressRight(
                latestCard,
                in: app,
                from: reached.frame,
                previousLabel: reached.label,
                retries: 3
            ) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame)")
                return
            }
            reached = moved
            walked.append(moved.frame)
        }
        let railFrame = element(latestRail, in: app).frame
        print(
            "RAIL-BACK twenty distance=20 start=\(start.frame) walked=\(walked)"
                + " focus=«\(reached.label)» \(reached.frame) rail=\(railFrame)"
                + " cards=[\(railCardFrames(latestCard, in: app))]"
        )
        XCTAssertNotEqual(reached.label, start.label, "Twenty Right presses stayed on the first card")
        XCTAssertTrue(
            railCard(labelled: start.label, latestCard, in: app) == nil,
            "After twenty Right presses the first card is still in the accessibility tree, which is the"
                + " four-card case: cards=[\(railCardFrames(latestCard, in: app))]"
        )
        capture(app, named: "home-rail-back-twenty-before-menu")

        assertMenuReturnsToStart(
            latestCard,
            railIdentifier: latestRail,
            in: app,
            first: start,
            panelProbe: "home.rail.latest.infoText"
        )
        XCTAssertNotEqual(
            focusedCard(latestCard, in: app)?.label,
            reached.label,
            "Menu stayed on «\(reached.label)»: neither the strip nor the focus moved"
        )
        capture(app, named: "home-rail-back-twenty-after-menu")
    }

    /// The favourites rail is a short strip that still scrolls: walking until its first card leaves the frame
    /// and pressing Menu once must put both the strip and the focus back on that first card.
    ///
    /// The rail exists only for a paired television; a signed-out run skips with the account state in the
    /// message rather than passing for the wrong reason.
    func testMenuReturnsToTheStartOfTheFavouritesRail() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        let rail = element("home.rail.favorites", in: app)
        guard rail.waitForExistence(timeout: loadTimeout) else {
            throw XCTSkip(
                "No «Обновления в избранном» rail in this run (signed out or no updates): focus is"
                    + " \(focusDescription(in: app))"
            )
        }
        XCTAssertTrue(
            focusStartOfRail("home.favoriteCard", in: app),
            "Focus never settled on the first card of «Обновления в избранном»"
        )
        let first = try XCTUnwrap(focusedCard("home.favoriteCard", in: app), "No card holds focus to start from")
        let start = (frame: first.frame, label: first.label)
        print(
            "RAIL-BACK favourites start=«\(start.label)» \(start.frame) rail=\(rail.frame)"
                + " cards=[\(railCardFrames("home.favoriteCard", in: app))]"
        )

        let walk = walkPastFirstCard(
            "home.favoriteCard",
            first: start,
            rail: rail.frame,
            in: app,
            maxSteps: 12
        )
        XCTAssertGreaterThanOrEqual(
            walk.distance,
            2,
            "Focus never moved off the first card of «Обновления в избранном»:"
                + " cards=[\(railCardFrames("home.favoriteCard", in: app))]"
        )
        print(
            "RAIL-BACK favourites distance=\(walk.distance) firstOnScreen=\(walk.firstStillOnScreen)"
                + " focus=«\(walk.reached.label)» \(walk.reached.frame)"
                + " cards=[\(railCardFrames("home.favoriteCard", in: app))]"
        )
        capture(app, named: "home-rail-back-favourites-before-menu")

        assertMenuReturnsToStart(
            "home.favoriteCard",
            railIdentifier: "home.rail.favorites",
            in: app,
            first: start,
            panelProbe: "home.rail.favorites.infoText"
        )
        capture(app, named: "home-rail-back-favourites-after-menu")
    }

    /// The same single-Menu return on «Ожидается сегодня», the third rail.
    func testMenuReturnsToTheStartOfTheExpectedRail() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        let rail = element("home.rail.expected", in: app)
        guard rail.waitForExistence(timeout: loadTimeout) else {
            throw XCTSkip("The service expects nothing else today; «Ожидается сегодня» is hidden by design")
        }
        XCTAssertTrue(
            focusStartOfRail("home.expectedCard", in: app),
            "Focus never settled on the first card of «Ожидается сегодня»"
        )
        let first = try XCTUnwrap(focusedCard("home.expectedCard", in: app), "No card holds focus to start from")
        let start = (frame: first.frame, label: first.label)
        print(
            "RAIL-BACK expected start=«\(start.label)» \(start.frame) rail=\(rail.frame)"
                + " cards=[\(railCardFrames("home.expectedCard", in: app))]"
        )

        let walk = walkPastFirstCard(
            "home.expectedCard",
            first: start,
            rail: rail.frame,
            in: app,
            maxSteps: 12
        )
        XCTAssertGreaterThanOrEqual(
            walk.distance,
            2,
            "Focus never moved off the first card of «Ожидается сегодня»:"
                + " cards=[\(railCardFrames("home.expectedCard", in: app))]"
        )
        print(
            "RAIL-BACK expected distance=\(walk.distance) firstOnScreen=\(walk.firstStillOnScreen)"
                + " focus=«\(walk.reached.label)» \(walk.reached.frame)"
                + " cards=[\(railCardFrames("home.expectedCard", in: app))]"
        )
        capture(app, named: "home-rail-back-expected-before-menu")

        assertMenuReturnsToStart(
            "home.expectedCard",
            railIdentifier: "home.rail.expected",
            in: app,
            first: start,
            panelProbe: "home.rail.expected.infoText"
        )
        capture(app, named: "home-rail-back-expected-after-menu")
    }

    /// Back on the arrow that ends «Ожидается сегодня» is the same return: the rail goes home and focuses its
    /// first poster, instead of leaving the section.
    func testMenuOnTheOpenScheduleTileReturnsToTheStartOfTheRail() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        let rail = element("home.rail.expected", in: app)
        guard rail.waitForExistence(timeout: loadTimeout) else {
            throw XCTSkip("The service expects nothing else today; «Ожидается сегодня» is hidden by design")
        }
        XCTAssertTrue(
            focusStartOfRail("home.expectedCard", in: app),
            "Focus never settled on the first card of «Ожидается сегодня»"
        )
        let first = try XCTUnwrap(focusedCard("home.expectedCard", in: app), "No card holds focus to start from")
        let start = (frame: first.frame, label: first.label)

        // The arrow is the strip's last slot, so it is not in the tree until focus has walked there.
        let tile = element("home.openScheduleTile", in: app)
        for _ in 0 ..< 40 {
            if tile.exists, tile.hasFocus {
                break
            }
            XCUIRemote.shared.press(.right)
            _ = UITestWait.until(2) { tile.exists && tile.hasFocus }
        }
        XCTAssertTrue(tile.hasFocus, "Focus never reached the «Открыть полное расписание» tile")
        print(
            "RAIL-BACK tile focused=\(tile.frame) first=«\(start.label)» \(start.frame)"
                + " cards=[\(railCardFrames("home.expectedCard", in: app))]"
        )
        capture(app, named: "home-rail-back-tile-before-menu")

        assertMenuReturnsToStart(
            "home.expectedCard",
            railIdentifier: "home.rail.expected",
            in: app,
            first: start,
            panelProbe: "home.rail.expected.infoText"
        )
        // The arrow is torn down with the strip's far end, so a live `hasFocus` query would throw once the
        // return has moved it out of the tree; the predicate is safe when nothing matches.
        let tileStillFocused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", "home.openScheduleTile"))
            .firstMatch
        XCTAssertFalse(tileStillFocused.exists, "Menu left focus on the arrow tile")
        capture(app, named: "home-rail-back-tile-after-menu")
    }

    /// The owner's television case: Back from so far into a rail that the lazy stack has already torn down the
    /// first poster. The first three tests walk four cards and pass because poster 0 is still materialised; here
    /// the walk continues until the tree no longer reports it, which is the state the recording showed.
    ///
    /// What the owner saw there: the caption panel switched to the first release (the rail set `focusedID`), but
    /// focus stayed on the distant card and the strip did not scroll. The assertions below check the two things
    /// the panel does not prove — where focus is and where the strip sits.
    func testMenuFromBeyondTheLazyWindowReturnsToTheFirstCard() throws {
        continueAfterFailure = false
        let app = launch([UITestLaunchArguments.resetSettings, railProbe])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let firstFrame = first.frame
        let firstLabel = first.label

        // Walk right until poster 0 leaves the tree. Every press is proven by the frame moving, and a press the
        // simulator dropped is retried; 40 is far more than the sixty-card rail needs to drop its first card.
        var reached = (frame: firstFrame, label: firstLabel)
        var distance = 0
        var firstCardLeftTheTree = false
        for step in 1 ... 40 {
            guard let moved = pressRight(
                latestCard,
                in: app,
                from: reached.frame,
                previousLabel: reached.label,
                retries: 3
            ) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame), distance \(step - 1)")
                return
            }
            reached = moved
            distance = step
            if !railHoldsCard(labelled: firstLabel, latestCard, in: app) {
                firstCardLeftTheTree = true
                break
            }
        }
        let railFrame = element(latestRail, in: app).frame
        print(
            "RAIL-BACK lazy distance=\(distance) firstCardInTree=\(!firstCardLeftTheTree)"
                + " focus=«\(reached.label)» \(reached.frame) cards=[\(railCardFrames(latestCard, in: app))]"
        )
        XCTAssertTrue(
            firstCardLeftTheTree,
            "After \(distance) Right presses the rail still reports its first card «\(firstLabel)», so the lazy"
                + " window has not been left and this test would only repeat the four-card one:"
                + " cards=[\(railCardFrames(latestCard, in: app))]"
        )
        capture(app, named: "home-rail-back-lazy-before-menu")

        XCUIRemote.shared.press(.menu)
        let returned = UITestWait.until(returnTimeout) {
            guard let focused = self.focusedCard(self.latestCard, in: app) else { return false }
            return abs(focused.frame.minX - firstFrame.minX) <= 2
        }
        let landed = focusedCard(latestCard, in: app)
        let panelProbe = element("home.rail.latest.infoText", in: app)
        let panelAfterMenu = panelTitle(in: panelProbe)
        print(
            "RAIL-BACK lazy after menu focused=\(landed.map { "«\($0.label)» \($0.frame)" } ?? "none")"
                + " first=«\(firstLabel)» \(firstFrame) panel=«\(panelAfterMenu)»"
                + " cards=[\(railCardFrames(latestCard, in: app))]"
        )
        XCTAssertTrue(
            returned,
            "Menu did not bring the rail back to its first card from \(distance) cards away: focus is"
                + " \(landed.map { "«\($0.label)» at \($0.frame)" } ?? "nowhere in the rail")"
                + " instead of «\(firstLabel)» at \(firstFrame); panel says «\(panelAfterMenu)»,"
                + " rail=\(railFrame), cards=[\(railCardFrames(latestCard, in: app))]"
        )
        let backOnFirst = try XCTUnwrap(landed, "No card holds focus after Menu")
        XCTAssertEqual(
            backOnFirst.label,
            firstLabel,
            "Menu landed on «\(backOnFirst.label)» instead of the first card «\(firstLabel)»"
        )
        XCTAssertLessThan(
            backOnFirst.frame.minX,
            railFrame.minX + screenInset + 90,
            "The first card came back far from the rail's leading edge: card x \(backOnFirst.frame.minX),"
                + " rail x \(railFrame.minX)"
        )
        let panel = panelCheck(in: app)
        XCTAssertTrue(panel.matched, "The caption panel does not describe the focused card: \(panel.detail)")
        capture(app, named: "home-rail-back-lazy-after-menu")
    }
}
