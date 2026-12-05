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

    /// One record per release for the «Продолжить просмотр» rail, most recently touched first.
    ///
    /// The rail shows what the viewer was watching, not only what can be resumed: a release
    /// whose last episode was watched to the end stays in it, carrying that finished record so
    /// the card can say «просмотрено». Per release the record is the newest **resumable** one
    /// when there is one, and the newest record of any kind otherwise.
    ///
    /// The order is the order of the release's last touch — the latest
    /// ``PlaybackProgress/updatedAt`` across **all** its records — because a card that shows a
    /// pause should still stand where the viewer left the show, not where that pause was written.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: One record per release with stored progress, or `[]` when the store cannot
    ///   enumerate its contents.
    func recentWatchingProgress(limit: Int) async -> [PlaybackProgress]

    /// Marks an episode watched, or forgets that mark.
    ///
    /// This is what the episode panel's ▶❚❚ button writes: the viewer decides, so no playback
    /// position is involved. A finished episode is stored at the end of the episode, which is
    /// what makes ``PlaybackProgress/isResumable`` answer `false` for it.
    ///
    /// - Parameters:
    ///   - finished: `true` to mark the episode watched, `false` to remove the mark.
    ///   - alias: Alias of the release the episode belongs to.
    ///   - episodeID: Identifier of the episode, matching ``Episode/id``.
    ///   - duration: Episode length in seconds, or `nil` when the API publishes none.
    /// - Returns: The record that was stored, or `nil` when there is nothing to write (an
    ///   empty release alias).
    func setEpisodeFinished(
        _ finished: Bool,
        forReleaseAlias alias: String,
        episodeID: UUID,
        duration: Double?
    ) async -> PlaybackProgress?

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

    /// Default implementation for stores that keep a single record per release: that record is
    /// the release's card, resumable or finished, so the plain listing is already the answer.
    ///
    /// ``PlaybackProgressStore`` overrides this because it keeps several episodes of a release
    /// and has to order them by the release's last touch.
    ///
    /// - Parameter limit: Maximum number of releases to return.
    /// - Returns: The same list as ``recentProgress(limit:)``, which is empty for a store that
    ///   cannot enumerate its contents.
    func recentWatchingProgress(limit: Int) async -> [PlaybackProgress] {
        await recentProgress(limit: limit)
    }

    /// Mark or unmark an episode as watched.
    ///
    /// The value is built from the record the store already has, so the card metadata —
    /// release title, poster and episode number — survives a mark the viewer made by hand.
    /// A store without a record for the episode simply creates one.
    ///
    /// - Parameters:
    ///   - finished: `true` to mark the episode watched, `false` to remove the mark.
    ///   - alias: Alias of the release; a blank one writes nothing.
    ///   - episodeID: Identifier of the episode.
    ///   - duration: Episode length in seconds, or `nil` when unknown.
    /// - Returns: The stored record, or `nil` for a blank alias.
    func setEpisodeFinished(
        _ finished: Bool,
        forReleaseAlias alias: String,
        episodeID: UUID,
        duration: Double?
    ) async -> PlaybackProgress? {
        guard !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let existing = await progress(forReleaseAlias: alias, episodeID: episodeID)
        // A duration the caller does not know is often already on the record from the player.
        let length = duration ?? existing?.duration
        let progress = PlaybackProgress(
            releaseAlias: alias,
            episodeID: episodeID,
            position: finished ? (length ?? 0) : 0,
            duration: length,
            releaseTitle: existing?.releaseTitle,
            posterURL: existing?.posterURL,
            episodeOrdinal: existing?.episodeOrdinal,
            isFinished: finished
        )
        await save(progress)
        return progress
    }
}
