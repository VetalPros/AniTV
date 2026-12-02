import Foundation
import SwiftUI

/// Hidden markers that let a UI test watch «Медиатека»'s traffic without putting test-only text in front of a
/// viewer.
///
/// Two things about the refresh are otherwise unobservable: whether a section that was visited twice asked the
/// service twice, and whether an update happened at all. Under ``argument`` the section publishes the running
/// totals of ``LibraryMetrics`` as one-point transparent elements; no production launch passes the argument,
/// and without it neither element is built, so neither can reach a real television.
enum LibraryProbe {
    /// Launch argument that exposes the «Медиатека» probes to the UI tests.
    static let argument = "-uiTestingLibraryProbe"

    /// Identifier whose value is the number of requests the section has issued.
    static let requestsIdentifier = "library.requests"
    /// Identifier whose value is the number of refresh cycles that did something.
    static let refreshesIdentifier = "library.refreshes"

    /// Identifier whose value is the outcome of the fixture sweep's self-check (`2->1` when only a foreign
    /// record on the same title survives, `2->0` if the sweep matched by alias).
    static let sweepIdentifier = "library.fixtureSweep"

    /// Identifier of the caption probe under «Продолжить просмотр».
    ///
    /// The panel itself is `accessibilityHidden` — every card already carries the same words — so its text can
    /// only be read through the probe, which the panel renders when a launch argument asks for it.
    static let continueInfoIdentifier = "library.continue.infoText"
    /// Identifier of the caption probe under «Избранное», used to prove a rail without history says nothing
    /// about episodes.
    static let favoritesInfoIdentifier = "library.favorites.infoText"

    /// Whether this process should expose probes at all.
    ///
    /// - Parameter arguments: Process arguments; injectable so the rule stays testable.
    /// - Returns: `true` when the UI-test argument is present.
    static func isEnabled(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(argument)
    }
}

/// The probe element itself: one transparent point that draws nothing and only carries a number.
///
/// `XCUIElement.value` is where the number lives — the label is empty on purpose, so nothing about the test
/// leaks into VoiceOver either.
struct LibraryProbeStamp: View {
    let identifier: String
    let value: String

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier(identifier)
            .accessibilityValue(Text(verbatim: value))
    }
}
