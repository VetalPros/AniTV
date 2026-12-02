import Foundation

/// The one preference the progress-sync layer owns: whether the account is kept up to date.
///
/// It ships **on**: syncing is what makes a position started on the phone continue on the television, and
/// the app asks nothing extra for it. Turning it off leaves every local record untouched and stops both
/// directions — nothing new is queued and the history is not read — until it is turned back on.
///
/// The flag lives in the app rather than in the Kit because the Kit's queue has no opinion about a
/// preference: it is a delivery mechanism, and the screen that shows the switch is here (`SettingsView`).
struct ProgressSyncSettings: Sendable, Equatable {
    /// Whether progress is sent to the account and the account's history is merged back.
    var isEnabled: Bool

    /// What a fresh install shows.
    static let defaults = ProgressSyncSettings(isEnabled: true)
}

/// Storage seam for ``ProgressSyncSettings``, so a UI test can use its own domain.
protocol ProgressSyncSettingsStoring: Sendable {
    /// Reads the stored switch.
    ///
    /// - Returns: The stored value, or `true` when nothing was ever written.
    func load() -> Bool
    /// Writes the switch, replacing what was there.
    ///
    /// - Parameter isEnabled: Value to persist.
    func save(_ isEnabled: Bool)
}

/// `UserDefaults`-backed ``ProgressSyncSettingsStoring``.
///
/// Preferences, not secrets: the session token never comes near this type. `UserDefaults` cannot tell
/// "never written" from "written as false", and syncing ships on, so an absent key reads as `true` rather
/// than as the `false` a plain `bool(forKey:)` would invent.
struct ProgressSyncSettingsStore: ProgressSyncSettingsStoring, @unchecked Sendable {
    /// Keys the store writes.
    enum Key {
        /// Whether progress is sent to the account and merged back.
        static let isEnabled = "tv.anitv.progressSync.enabled"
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
    /// - Returns: The stored value, or the shipped default when the key was never written.
    func load() -> Bool {
        defaults.object(forKey: Key.isEnabled) as? Bool ?? ProgressSyncSettings.defaults.isEnabled
    }

    /// Stores the switch.
    ///
    /// - Parameter isEnabled: Value to persist.
    func save(_ isEnabled: Bool) {
        defaults.set(isEnabled, forKey: Key.isEnabled)
    }
}
