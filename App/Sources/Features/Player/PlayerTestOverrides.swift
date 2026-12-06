import Foundation

/// Launch-argument overrides for the player, in the same spirit as the app's other UI-test seams.
///
/// The skip hint only appears while the playhead is inside an opening or an ending, and a test cannot
/// spend twenty minutes of playback reaching the ending. A launch argument lets a test start the episode
/// at an arbitrary second; production never passes it.
enum PlayerTestOverrides {
    /// Launch argument with the playback position, in seconds, to start from.
    static let startAtArgument = "-uiTestingStartAt"
    /// Launch argument that starts playback two seconds into the episode's opening.
    static let startAtOpeningArgument = "-uiTestingStartAtOpening"
    /// Launch argument that makes the episode picker start on an episode with an opening.
    static let pickEpisodeWithOpeningArgument = "-uiTestingPickEpisodeWithOpening"
    /// Launch argument that makes the picker start on an episode whose ending runs into the end of the file.
    static let pickEpisodeWithShortEndingArgument = "-uiTestingPickEpisodeWithShortEnding"
    /// Launch argument with the auto-skip countdown in seconds, so a test can watch it run out quickly.
    ///
    /// One value shortens both scenarios and keeps their ratio: the setting-off countdown is twice it.
    static let skipCountdownArgument = "-uiTestingSkipCountdown"
    /// Launch argument that starts playback two seconds into the episode's ending.
    static let startAtEndingArgument = "-uiTestingStartAtEnding"
    /// Launch argument with the number of seconds before the end to start playback from.
    ///
    /// Reaching the end of a real episode takes the whole episode. Autoplay is decided by the real
    /// `AVPlayerItemDidPlayToEndTime` of the real stream, so the test only shortens the way there: it starts the
    /// stream a few seconds before its end and lets it play out. Nothing about the end event is simulated.
    static let startNearEndArgument = "-uiTestingStartNearEnd"
    /// Launch argument that makes the picker start on an episode with both a previous and a next episode.
    static let pickEpisodeWithNeighborsArgument = "-uiTestingPickEpisodeWithNeighbors"
    /// Launch argument that makes the picker start on the last playable episode of the release.
    static let pickLastEpisodeArgument = "-uiTestingPickLastEpisode"
    /// Launch argument that exposes the episode the player is running to the UI tests.
    static let probeArgument = "-uiTestingPlayerProbe"

    /// Position the app should start playback at, when the argument is present and valid.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: Seconds to seek to, or `nil` for the request's own position.
    static func startAt(arguments: [String] = ProcessInfo.processInfo.arguments) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: startAtArgument),
              arguments.indices.contains(index + 1),
              let value = TimeInterval(arguments[index + 1]),
              value >= 0
        else {
            return nil
        }
        return value
    }

    /// Whether playback should start inside the opening.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the opening argument is present.
    static func startsAtOpening(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(startAtOpeningArgument)
    }

    /// Whether the picker should prefer an episode that has an opening.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the argument is present.
    static func picksEpisodeWithOpening(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(pickEpisodeWithOpeningArgument)
    }

    /// Auto-skip countdown the player should count from, when the test asks for a shorter one.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: Seconds of the five-second countdown, or `nil` for the production value.
    static func skipCountdown(arguments: [String] = ProcessInfo.processInfo.arguments) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: skipCountdownArgument),
              arguments.indices.contains(index + 1),
              let seconds = Double(arguments[index + 1]),
              seconds > 0
        else {
            return nil
        }
        return seconds
    }

    /// Whether the picker should prefer an episode whose ending runs into the end of the file.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the argument is present.
    static func picksEpisodeWithShortEnding(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(pickEpisodeWithShortEndingArgument)
    }

    /// Whether playback should start inside the ending.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the ending argument is present.
    static func startsAtEnding(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(startAtEndingArgument)
    }

    /// How long before the end playback should start, when the test asks for it.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: Seconds of tail to keep, or `nil` for the request's own position.
    static func startNearEnd(arguments: [String] = ProcessInfo.processInfo.arguments) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: startNearEndArgument),
              arguments.indices.contains(index + 1),
              let value = TimeInterval(arguments[index + 1]),
              value >= 0
        else {
            return nil
        }
        return value
    }

    /// Whether the picker should prefer an episode with both neighbours.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the argument is present.
    static func picksEpisodeWithNeighbors(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(pickEpisodeWithNeighborsArgument)
    }

    /// Whether the picker should prefer the last playable episode.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the argument is present.
    static func picksLastEpisode(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(pickLastEpisodeArgument)
    }

    /// Whether the player should expose the episode it is running to the accessibility tree.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the probe argument is present.
    static func exposesProbe(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(probeArgument)
    }
}
