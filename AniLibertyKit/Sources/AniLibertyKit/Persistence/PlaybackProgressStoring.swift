import Foundation

/// Persistence seam for playback positions.
///
/// The app depends on this protocol, not on ``PlaybackProgressStore``, so previews and UI
/// tests can inject an in-memory fake. Methods are asynchronous because the production
/// implementation may be an actor or a thread-safe service.
///
/// A release may have progress for several episodes at once; ``progress(forReleaseAlias:)``
/// answers with the most recent one, which is what the «Продолжить» button on the release
/// detail screen needs.
public protocol PlaybackProgressStoring: Sendable {
    /// Most recent progress stored for a release, resumable or not.
    ///
    /// - Parameter alias: Alias of the release, e.g. `mezametara-saikyou-soubi`.
    /// - Returns: The most recently updated record of the release, or `nil` when there is
    ///   none or the payload cannot be read.
    func progress(forReleaseAlias alias: String) async -> PlaybackProgress?

    /// Progress stored for one specific episode of a release.
    ///
    /// - Parameters:
    ///   - alias: Alias of the release.
    ///   - episodeID: Identifier of the episode, matching ``Episode/id``.
    /// - Returns: The record of that episode, or `nil` when it was never played.
    func progress(forReleaseAlias alias: String, episodeID: UUID) async -> PlaybackProgress?

    /// Latest **resumable** progress of a release.
    ///
    /// The release detail screen uses this to decide between «Смотреть» and «Продолжить»:
    /// a store that keeps several episodes has to look for the newest record that is worth
    /// resuming instead of taking the newest record and testing it afterwards. Otherwise a
    /// finished episode (or the first second of one, written by autoplay) hides a perfectly
    /// good pause on an earlier episode.
    ///
    /// - Parameter alias: Alias of the release, e.g. `mezametara-saikyou-soubi`.
    /// - Returns: The newest record whose ``PlaybackProgress/isResumable`` holds, or `nil`.
    func resumableProgress(forReleaseAlias alias: String) async -> PlaybackProgress?

    /// Latest record of every release, newest first, at most `limit` entries.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: One record per release with stored progress, or `[]` when the store
    ///   cannot enumerate its contents.
    func recentProgress(limit: Int) async -> [PlaybackProgress]

    /// Latest **resumable** record of every release, newest first, at most `limit` entries.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: One record per release whose episode is worth resuming, or `[]` when the
    ///   store cannot enumerate its contents.
    func recentResumableProgress(limit: Int) async -> [PlaybackProgress]

    /// Stores a progress value, replacing the previous record of the same episode.
    ///
    /// Records of other episodes of the same release are kept.
    ///
    /// - Parameter progress: Value recorded by the player.
    func save(_ progress: PlaybackProgress) async

    /// Forgets every stored record of a release.
    ///
    /// - Parameter alias: Alias of the release to forget.
    func clearProgress(forReleaseAlias alias: String) async
}

public extension PlaybackProgressStoring {
    /// Default implementation for stores that keep a single record per release: the
    /// record counts only when it belongs to the requested episode.
    ///
    /// - Parameters:
    ///   - alias: Alias of the release.
    ///   - episodeID: Identifier of the episode.
    /// - Returns: The record of that episode, or `nil`.
    func progress(forReleaseAlias alias: String, episodeID: UUID) async -> PlaybackProgress? {
        guard let progress = await progress(forReleaseAlias: alias), progress.episodeID == episodeID else {
            return nil
        }
        return progress
    }

    /// Default implementation for stores that cannot enumerate their contents.
    ///
    /// A request-scoped fake only knows the releases it was asked about, so it reports no
    /// list at all rather than inventing one. ``PlaybackProgressStore`` overrides this with
    /// a real listing of its persistence domain.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: An empty list.
    func recentProgress(limit _: Int) async -> [PlaybackProgress] {
        []
    }

    /// Default implementation for stores that cannot enumerate their contents.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: An empty list.
    func recentResumableProgress(limit _: Int) async -> [PlaybackProgress] {
        []
    }

    /// Default implementation for stores that keep a single record per release: that record
    /// counts only when ``PlaybackProgress/isResumable`` holds.
    ///
    /// ``PlaybackProgressStore`` overrides this and looks through every episode of the release,
    /// because the newest record may be a finished episode while an earlier one is paused.
    ///
    /// - Parameter alias: Alias of the release, e.g. `mezametara-saikyou-soubi`.
    /// - Returns: The stored progress when ``PlaybackProgress/isResumable`` holds,
    ///   otherwise `nil`.
    func resumableProgress(forReleaseAlias alias: String) async -> PlaybackProgress? {
        guard let progress = await progress(forReleaseAlias: alias), progress.isResumable else {
            return nil
        }
        return progress
    }

    /// Progress of one episode, but only when it is worth resuming.
    ///
    /// The player uses this when it opens an episode.
    ///
    /// - Parameters:
    ///   - alias: Alias of the release.
    ///   - episodeID: Identifier of the episode.
    /// - Returns: The stored progress when ``PlaybackProgress/isResumable`` holds,
    ///   otherwise `nil`.
    func resumableProgress(forReleaseAlias alias: String, episodeID: UUID) async -> PlaybackProgress? {
        guard let progress = await progress(forReleaseAlias: alias, episodeID: episodeID),
              progress.isResumable
        else {
            return nil
        }
        return progress
    }
}
