import Foundation

/// How the player should treat openings, endings and the end of an episode without asking.
///
/// The two skip switches are off by default: a viewer who never opened the settings must still see the skip
/// control and decide for themselves. Turning one on means "do not show me this part", and the player then
/// seeks past it silently.
///
/// Autoplay is the opposite kind of promise: it is on by default, because watching a series means watching the
/// next episode. Turning it off makes the player stop at the end of an episode, exactly as it did before the
/// switch existed.
///
/// Frame-rate matching is on by default too: asking the television to switch to the rate the video was made in
/// is what makes a 23.976 fps film look like a film instead of stuttering at 60 Hz. Turning it off leaves the
/// display exactly as the viewer set it.
public struct PlaybackSettings: Sendable, Equatable {
    /// Seek past every opening automatically.
    public var skipsOpenings: Bool
    /// Seek past every ending automatically.
    public var skipsEndings: Bool
    /// Start the next episode by itself when the current one reaches its end.
    public var autoplaysNextEpisode: Bool
    /// Ask the television to switch its refresh rate to the frame rate of the video being played.
    public var matchesDisplayFrameRate: Bool

    /// Settings a fresh install starts with: nothing is skipped, the next episode continues by itself, and the
    /// display follows the video.
    public static let defaults = PlaybackSettings(
        skipsOpenings: false,
        skipsEndings: false,
        autoplaysNextEpisode: true,
        matchesDisplayFrameRate: true
    )

    /// Creates settings.
    ///
    /// - Parameters:
    ///   - skipsOpenings: Whether openings are skipped without asking.
    ///   - skipsEndings: Whether endings are skipped without asking.
    ///   - autoplaysNextEpisode: Whether the next episode starts when the current one ends. Defaults to the
    ///     shipped behaviour, so a caller that predates the switch keeps it.
    ///   - matchesDisplayFrameRate: Whether the display follows the video's frame rate. Defaults to the shipped
    ///     behaviour, so a caller that predates the switch keeps it.
    public init(
        skipsOpenings: Bool,
        skipsEndings: Bool,
        autoplaysNextEpisode: Bool = true,
        matchesDisplayFrameRate: Bool = true
    ) {
        self.skipsOpenings = skipsOpenings
        self.skipsEndings = skipsEndings
        self.autoplaysNextEpisode = autoplaysNextEpisode
        self.matchesDisplayFrameRate = matchesDisplayFrameRate
    }
}

/// Storage seam for ``PlaybackSettings`` so the app can inject a throwaway domain in tests.
public protocol PlaybackSettingsStoring: Sendable {
    /// Reads the stored settings.
    ///
    /// - Returns: The stored value, or ``PlaybackSettings/defaults`` when nothing usable is stored.
    func load() async -> PlaybackSettings
    /// Writes the settings, replacing what was there.
    ///
    /// - Parameter settings: Value to persist.
    func save(_ settings: PlaybackSettings) async
}

/// `UserDefaults`-backed ``PlaybackSettingsStoring``.
///
/// These are preferences, not secrets: the token never comes near this type. A payload that cannot be decoded
/// reads as ``PlaybackSettings/defaults`` so a broken domain can never leave the app in a state nobody chose.
public final class PlaybackSettingsStore: PlaybackSettingsStoring {
    /// Keys the store writes.
    public enum Key {
        /// Whether openings are skipped automatically.
        public static let skipsOpenings = "tv.anitv.playback.skipsOpenings"
        /// Whether endings are skipped automatically.
        public static let skipsEndings = "tv.anitv.playback.skipsEndings"
        /// Whether the next episode starts when the current one ends.
        public static let autoplaysNextEpisode = "tv.anitv.playback.autoplaysNextEpisode"
        /// Whether the display follows the video's frame rate.
        public static let matchesDisplayFrameRate = "tv.anitv.playback.matchesDisplayFrameRate"
    }

    private let defaults: DefaultsBox

    /// Creates a store.
    ///
    /// - Parameter defaults: Domain to persist into — `.standard` in the app, a throwaway suite in tests.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = DefaultsBox(defaults)
    }

    /// Reads the stored settings.
    ///
    /// - Returns: Stored switches, or ``PlaybackSettings/defaults`` when a key was never written.
    public func load() async -> PlaybackSettings {
        PlaybackSettings(
            skipsOpenings: defaults.value.bool(forKey: Key.skipsOpenings),
            skipsEndings: defaults.value.bool(forKey: Key.skipsEndings),
            // `bool(forKey:)` cannot tell "never written" from "written as false", and autoplay ships on, so
            // the default is applied here instead of becoming a value the viewer did not choose.
            autoplaysNextEpisode: defaults.value.object(forKey: Key.autoplaysNextEpisode) as? Bool
                ?? PlaybackSettings.defaults.autoplaysNextEpisode,
            // Same reasoning for frame-rate matching: it ships on, so an absent key must read as `true`
            // rather than as the `false` that `bool(forKey:)` would invent.
            matchesDisplayFrameRate: defaults.value.object(forKey: Key.matchesDisplayFrameRate) as? Bool
                ?? PlaybackSettings.defaults.matchesDisplayFrameRate
        )
    }

    /// Stores the settings.
    ///
    /// - Parameter settings: Value to persist.
    public func save(_ settings: PlaybackSettings) async {
        defaults.value.set(settings.skipsOpenings, forKey: Key.skipsOpenings)
        defaults.value.set(settings.skipsEndings, forKey: Key.skipsEndings)
        defaults.value.set(settings.autoplaysNextEpisode, forKey: Key.autoplaysNextEpisode)
        defaults.value.set(settings.matchesDisplayFrameRate, forKey: Key.matchesDisplayFrameRate)
    }
}
