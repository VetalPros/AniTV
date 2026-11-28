import XCTest

/// Proof of the two account-backed surfaces the release screen grew: the ten-star rating and the
/// collection picker.
///
/// The signed-out half needs no account and is deterministic (`-uiTestingSignedOut`). The signed-in
/// half runs against the simulator's disposable account: it reads the current state, changes it,
/// checks that the interface followed, and restores the original state in a `defer`.
final class DetailAccountUITests: XCTestCase {
    private let feedTimeout: TimeInterval = 60
    private let screenTimeout: TimeInterval = 30
    private let settleTimeout: TimeInterval = 0.5

    /// Collections in the order the picker draws them.
    private let collectionIDs = ["PLANNED", "WATCHED", "WATCHING", "POSTPONED", "ABANDONED"]

    // MARK: Signed out

    @MainActor
    func testSignedOutRatingAndCollectionInviteToSignIn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunchArguments.signedOut]
        app.launch()
        openFirstRelease(in: app)

        // The rating block explains how to pair instead of offering a live slider.
        let ratingMessage = element(identifier: "detail.ratingMessage", in: app)
        XCTAssertTrue(
            ratingMessage.waitForExistence(timeout: screenTimeout),
            "A signed-out release screen shows no sign-in invitation under the rating"
        )
        XCTAssertFalse(
            ratingMessage.label.isEmpty,
            "The rating invitation is empty"
        )
        // The bar is not focusable without a session, and walking to it must not change anything.
        XCTAssertFalse(
            focusRatingSlider(in: app),
            "The rating bar takes focus without a session"
        )

        // The stars still exist as an indicator, at zero, and do not open anything.
        let stars = element(identifier: "detail.ratingStars", in: app)
        XCTAssertTrue(stars.exists, "The ten-star indicator is missing")
        XCTAssertEqual(stars.value as? String, "0", "A signed-out screen shows a non-zero own rating")

        // «В коллекцию» explains the same thing and must not open the picker.
        XCTAssertTrue(focusCollectionButton(in: app), "«В коллекцию» cannot be focused")
        XCUIRemote.shared.press(.select)
        let collectionMessage = element(identifier: "detail.collectionMessage", in: app)
        XCTAssertTrue(
            collectionMessage.waitForExistence(timeout: screenTimeout),
            "Pressing «В коллекцию» without a session showed no sign-in invitation"
        )
        XCTAssertFalse(collectionMessage.label.isEmpty, "The collection invitation is empty")
        XCTAssertFalse(
            element(identifier: "collectionPicker.screen", in: app).exists,
            "The collection picker opened without a session"
        )
        XCTAssertTrue(element(identifier: "detail.screen", in: app).exists, "The screen left the detail page")
        attach(app, named: "detail-account-signed-out")
    }

    // MARK: Signed in

    @MainActor
    func testRatingAndCollectionRoundTripOnSignedInAccount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        guard ShellNavigator.accountSignedIn(in: app) == true else {
            throw XCTSkip("The simulator has no account; the signed-in rating/collection test needs one.")
        }

        openFirstRelease(in: app)

        guard let originalRating = ratingValue(in: app) else {
            throw XCTSkip("The rating indicator exposes no numeric value")
        }
        let initialCollection = readCollection(in: app)
        guard initialCollection.opened else {
            XCTFail("The collection picker did not open, so the current status is unknown")
            return
        }
        let originalCollection = initialCollection.status

        // Best effort: whatever else fails, put the account back the way it was.
        defer {
            if app.state == .runningForeground {
                restoreCollection(originalCollection, in: app)
                restoreRating(originalRating, in: app)
            }
        }

        try exerciseCollection(original: originalCollection, in: app)
        try exerciseRating(original: originalRating, in: app)
    }

    /// Sets a status the release was not in, verifies it from the picker, then restores it.
    @MainActor
    private func exerciseCollection(original: String?, in app: XCUIApplication) throws {
        let target = original == "WATCHING" ? "PLANNED" : "WATCHING"
        XCTAssertTrue(applyCollection(target, in: app), "The collection did not accept «\(target)»")
        XCTAssertEqual(
            readCollection(in: app).status,
            target,
            "The picker does not mark the status that was just chosen"
        )
        attach(app, named: "detail-account-collection")

        if let original {
            XCTAssertTrue(applyCollection(original, in: app), "The collection did not return to «\(original)»")
            XCTAssertEqual(
                readCollection(in: app).status,
                original,
                "The original collection status was not restored"
            )
        } else {
            XCTAssertTrue(removeFromCollections(in: app), "The release was not removed from its collections")
            XCTAssertNil(readCollection(in: app).status, "The release is still in a collection after removal")
        }
    }

    /// Moves the slider to a score it did not have, checks the indicator, then puts the old score back.
    @MainActor
    private func exerciseRating(original: Int, in app: XCUIApplication) throws {
        let target = original == 7 ? 8 : 7
        XCTAssertTrue(focusRatingSlider(in: app), "The rating slider cannot be focused with the remote")
        XCTAssertTrue(
            setRating(target, in: app),
            "The slider did not reach \(target); the indicator shows \(ratingValue(in: app).map(String.init) ?? "nothing")"
        )
        // The request is sent 700 ms after the last change; give it time to land before reading again.
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(ratingValue(in: app), target, "The rating was not kept after the debounce window")
        attach(app, named: "detail-account-rating")

        XCTAssertTrue(
            setRating(original, in: app),
            "The rating did not return to \(original)"
        )
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(ratingValue(in: app), original, "The original rating was not restored")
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
    ///
    /// A bar that already holds focus consumes Left/Right for the score, so the walk refuses to start
    /// from it instead of silently changing the viewer's rating.
    @MainActor
    private func focusCollectionButton(in app: XCUIApplication) -> Bool {
        for _ in 0 ..< 3 {
            if isFocused(identifier: "detail.collectionButton", in: app) {
                return true
            }
            if isFocused(identifier: "detail.ratingSlider", in: app) {
                return false
            }
            for _ in 0 ..< 4 {
                if isFocused(identifier: "detail.collectionButton", in: app) {
                    return true
                }
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: settleTimeout)
            }
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: settleTimeout)
        }
        return isFocused(identifier: "detail.collectionButton", in: app)
    }

    /// One Right from the collection button lands on the bar.
    @MainActor
    private func focusRatingSlider(in app: XCUIApplication) -> Bool {
        if isFocused(identifier: "detail.ratingSlider", in: app) {
            return true
        }
        guard focusCollectionButton(in: app) else { return false }
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: settleTimeout)
        return isFocused(identifier: "detail.ratingSlider", in: app)
    }

    @MainActor
    private func openCollectionPicker(in app: XCUIApplication) -> Bool {
        guard focusCollectionButton(in: app) else { return false }
        let picker = element(identifier: "collectionPicker.screen", in: app)
        // A dropped Select is a known simulator behaviour; press again only if nothing opened.
        for _ in 0 ..< 2 {
            XCUIRemote.shared.press(.select)
            if picker.waitForExistence(timeout: 10) {
                return true
            }
        }
        return false
    }

    /// Result of looking at the picker: `opened` separates "no collection" from "the screen did not
    /// open", which both used to be `nil`.
    private struct CollectionSnapshot {
        let opened: Bool
        let status: String?
    }

    /// Reads the marked status by opening the picker and looking for the selected row.
    @MainActor
    private func readCollection(in app: XCUIApplication) -> CollectionSnapshot {
        guard openCollectionPicker(in: app) else { return CollectionSnapshot(opened: false, status: nil) }
        let current = collectionIDs.first { identifier in
            let value = element(identifier: "collectionPicker.option.\(identifier)", in: app).value as? String
            return value?.isEmpty == false
        }
        XCUIRemote.shared.press(.menu)
        _ = UITestWait.forDisappearance(of: element(identifier: "collectionPicker.screen", in: app), timeout: 10)
        Thread.sleep(forTimeInterval: settleTimeout)
        return CollectionSnapshot(opened: true, status: current)
    }

    @MainActor
    private func applyCollection(_ identifier: String, in app: XCUIApplication) -> Bool {
        guard openCollectionPicker(in: app),
              focusCollectionRow("collectionPicker.option.\(identifier)", in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.forDisappearance(
            of: element(identifier: "collectionPicker.screen", in: app),
            timeout: screenTimeout
        )
    }

    @MainActor
    private func removeFromCollections(in app: XCUIApplication) -> Bool {
        guard openCollectionPicker(in: app),
              focusCollectionRow("collectionPicker.remove", in: app) else { return false }
        XCUIRemote.shared.press(.select)
        return UITestWait.forDisappearance(
            of: element(identifier: "collectionPicker.screen", in: app),
            timeout: screenTimeout
        )
    }

    /// Walks the picker's single column until the requested row holds focus.
    @MainActor
    private func focusCollectionRow(_ identifier: String, in app: XCUIApplication, attempts: Int = 8) -> Bool {
        if isFocused(identifier: identifier, in: app) {
            return true
        }
        for _ in 0 ..< attempts {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.35)
            if isFocused(identifier: identifier, in: app) {
                return true
            }
        }
        for _ in 0 ..< attempts {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
            if isFocused(identifier: identifier, in: app) {
                return true
            }
        }
        return isFocused(identifier: identifier, in: app)
    }

    /// Steps the bar until the indicator reports `target`, observing the value after every press.
    ///
    /// A press can be dropped by the simulator, and entering the bar can consume one step; reading the
    /// indicator between presses keeps the test honest about what the interface actually shows.
    @MainActor
    private func setRating(_ target: Int, in app: XCUIApplication) -> Bool {
        guard focusRatingSlider(in: app) else { return false }
        for _ in 0 ..< 24 {
            guard let current = ratingValue(in: app) else { return false }
            if current == target {
                return true
            }
            if !isFocused(identifier: "detail.ratingSlider", in: app) {
                guard focusRatingSlider(in: app) else { return false }
            }
            XCUIRemote.shared.press(current < target ? .right : .left)
            Thread.sleep(forTimeInterval: 0.45)
        }
        return ratingValue(in: app) == target
    }

    @MainActor
    private func restoreCollection(_ original: String?, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists else { return }
        let current = readCollection(in: app)
        guard current.opened, current.status != original else { return }
        if let original {
            _ = applyCollection(original, in: app)
        } else {
            _ = removeFromCollections(in: app)
        }
    }

    @MainActor
    private func restoreRating(_ original: Int, in app: XCUIApplication) {
        guard element(identifier: "detail.screen", in: app).exists, let current = ratingValue(in: app),
              current != original, focusRatingSlider(in: app) else { return }
        _ = setRating(original, in: app)
        Thread.sleep(forTimeInterval: 2)
    }

    // MARK: Queries

    @MainActor
    private func ratingValue(in app: XCUIApplication) -> Int? {
        (element(identifier: "detail.ratingStars", in: app).value as? String).flatMap(Int.init)
    }

    @MainActor
    private func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
