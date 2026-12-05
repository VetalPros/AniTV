import Foundation

/// The «Отметка серий кнопкой ▶❚❚» preference: whether the episode panel's play/pause button marks an episode
/// watched instead of doing nothing.
///
/// It ships **on**. The gesture has no other affordance in the panel — no menu, no long press — so the plate the
/// card shows after the press is the only explanation the viewer gets, and a switch that started off would hide
/// the feature from everybody. Turning it off leaves every stored mark alone and only stops the panel from
/// reacting to the button.
struct EpisodeMarkingSettings: Sendable, Equatable {
    /// Whether ▶❚❚ on an episode card marks or unmarks the episode.
    var isEnabled: Bool

    /// What a fresh install shows.
    static let defaults = EpisodeMarkingSettings(isEnabled: true)
}

/// Storage seam for ``EpisodeMarkingSettings``.
///
/// Preferences, not secrets: the session token never comes near this type. The reads are synchronous because the
/// release screen asks once, when it appears, and must have the answer before the panel can be opened.
struct EpisodeMarkingSettingsStore {
    /// Keys the store writes.
    enum Key {
        /// Whether the episode panel reacts to ▶❚❚.
        static let isEnabled = "tv.anitv.episodeMarking.enabled"
    }

    private let defaults: UserDefaults

    /// Creates a store.
    ///
    /// - Parameter defaults: Domain to persist into — `.standard` in the app, a throwaway suite in tests.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Reads the stored switch.
    ///
    /// `UserDefaults` cannot tell "never written" from "written as false", and the gesture ships on, so an
    /// absent key reads as the default rather than as the `false` a plain `bool(forKey:)` would invent.
    ///
    /// - Returns: The stored value, or ``EpisodeMarkingSettings/defaults`` when nothing was ever written.
    func load() -> Bool {
        defaults.object(forKey: Key.isEnabled) as? Bool ?? EpisodeMarkingSettings.defaults.isEnabled
    }

    /// Stores the switch.
    ///
    /// - Parameter isEnabled: Whether the episode panel reacts to ▶❚❚.
    func save(_ isEnabled: Bool) {
        defaults.set(isEnabled, forKey: Key.isEnabled)
    }
}

extension EpisodeMarkingSettingsStore {
    /// Puts the switch back to its shipped value for a UI test that asked for clean defaults.
    ///
    /// It runs from `AniTVApp/init()`, before the first view exists, and not from the shell's asynchronous reset:
    /// the release screen reads the switch when it appears, and a reset that finishes after that write would
    /// leave the screen with the previous run's answer.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    static func restoreDefaultsIfAsked(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(PlaybackTestArguments.resetSettings) else { return }
        EpisodeMarkingSettingsStore().save(EpisodeMarkingSettings.defaults.isEnabled)
    }
}

/// The launch arguments the settings screens share with the UI tests.
enum PlaybackTestArguments {
    /// Restores the playback switches to their shipped values (`RootShellView.resetSettingsIfAsked`).
    static let resetSettings = "-uiTestingResetSettings"
}
