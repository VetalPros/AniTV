import Foundation
import SwiftUI

/// Hidden markers that let the UI tests observe the «Главная» rails without putting test-only text in front of a
/// viewer.
///
/// Two things about the rails are otherwise unobservable from XCUITest: how many cards the endless
/// «Самое актуальное» rail has actually loaded, and what the caption panel currently says (it is
/// `accessibilityHidden`, so VoiceOver does not read it twice). Under ``argument`` the rail publishes both as
/// one-point transparent elements; no production launch passes the argument, and without it neither element is
/// built, so neither can reach a real television.
enum HomeProbe {
    /// Launch argument that exposes the «Главная» probes to the UI tests.
    static let argument = "-uiTestingHomeProbe"

    /// Identifier whose value is the number of releases «Самое актуальное» currently holds.
    static let latestLoadedCountIdentifier = "home.latest.loadedCount"
    /// Identifier whose value is the caption panel of «Самое актуальное».
    static let latestInfoIdentifier = "home.rail.latest.infoText"
    /// Identifier whose value is the caption panel of «Обновления в избранном».
    static let favoritesInfoIdentifier = "home.rail.favorites.infoText"
    /// Identifier whose value is the caption panel of «Ожидается сегодня».
    static let expectedInfoIdentifier = "home.rail.expected.infoText"

    /// Whether this process should expose probes at all.
    ///
    /// - Parameter arguments: Process arguments; injectable so the rule stays testable.
    /// - Returns: `true` when the UI-test argument is present.
    static func isEnabled(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(argument)
    }

    /// Counter stamp for `identifier`, or `nil` when this launch is not a probe launch.
    ///
    /// - Parameters:
    ///   - identifier: Accessibility identifier the test looks the element up by.
    ///   - count: Number the rail has loaded.
    ///   - arguments: Process arguments; injectable for tests.
    /// - Returns: A stamp the rail can place in an overlay, or `nil` in production.
    static func count(
        _ identifier: String,
        count: Int,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> HomeProbeStamp? {
        stamp(identifier, value: String(count), arguments: arguments)
    }

    /// Text stamp for `identifier`, or `nil` when this launch is not a probe launch.
    ///
    /// - Parameters:
    ///   - identifier: Accessibility identifier the test looks the element up by.
    ///   - value: Text the panel is showing.
    ///   - arguments: Process arguments; injectable for tests.
    /// - Returns: A stamp the panel can place beside its content, or `nil` in production.
    static func text(
        _ identifier: String,
        value: String,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> HomeProbeStamp? {
        stamp(identifier, value: value, arguments: arguments)
    }

    private static func stamp(_ identifier: String, value: String, arguments: [String]) -> HomeProbeStamp? {
        guard isEnabled(arguments: arguments) else { return nil }
        return HomeProbeStamp(identifier: identifier, value: value)
    }
}

/// The probe element itself: one transparent point that draws nothing and only carries a value.
///
/// `XCUIElement.value` is where the number or the panel text lives — the label is empty on purpose, so nothing
/// about the test leaks into VoiceOver either.
struct HomeProbeStamp: View {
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
