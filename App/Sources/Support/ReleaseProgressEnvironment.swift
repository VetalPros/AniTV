import AniLibertyKit
import Foundation

/// Where the release screen keeps playback records, and the one launch argument that moves them aside.
///
/// A production launch keeps the viewer's own domain. The episode-marking UI test passes ``suiteArgument``: the
/// screen then reads and writes a throwaway suite, so a mark made by a test cannot outlive the run and cannot
/// reshuffle «Продолжить просмотр» for the suites that follow. The suite is emptied from `AniTVApp/init()`, before
/// the first view exists, so the test always starts from "nothing watched" — the state a single ▶❚❚ press is
/// measured against.
///
/// The library rail is deliberately not moved: it reads the standard domain, so nothing a test writes through
/// the release screen can appear as the viewer's history.
enum ReleaseProgressEnvironment {
    /// Launch argument that moves the release screen's records into a throwaway suite.
    static let suiteArgument = "-uiTestingProgressSuite"

    /// Domain of the throwaway suite; a constant so a rerun finds and empties the same one.
    private static let suiteName = "tv.anitv.uitests.playbackProgress"

    /// Whether this process keeps the release screen's records away from the viewer's domain.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the UI-test argument is present.
    static func isIsolated(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(suiteArgument)
    }

    /// The store the release screen writes into.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: The viewer's store, or the throwaway suite for a launch that asked for one.
    static func store(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> any PlaybackProgressStoring {
        PlaybackProgressStore(defaults: isIsolated(arguments: arguments) ? suite : .standard)
    }

    /// Empties the throwaway suite when this launch asked for it.
    ///
    /// Only the store's own keys are removed, so a suite shared with something else keeps its other values.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    static func prepare(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard isIsolated(arguments: arguments) else { return }
        let defaults = suite
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(PlaybackProgressStore.keyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private static var suite: UserDefaults {
        // The name is a constant, so the failable initialiser cannot say no in practice; falling back to the
        // standard domain keeps the screen working instead of crashing if it ever does.
        UserDefaults(suiteName: suiteName) ?? .standard
    }
}
