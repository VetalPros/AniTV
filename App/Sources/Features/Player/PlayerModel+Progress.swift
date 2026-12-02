import AniLibertyKit
import Foundation

/// Where the player keeps its position: the periodic writes of a running episode and the final one on the way
/// out, which is awaited because the release screen reads the progress as soon as the player is gone.
///
/// Every record written locally is also handed to ``ProgressSyncService`` when syncing is on. The queue — not
/// this file — owns the ten-second window per episode and the rate limit, so the player keeps a single rule:
/// one write, one feed. Nothing here waits for the network.
extension PlayerModel {
    // MARK: Progress

    /// Writes the current position when the last write is older than ``progressSaveInterval``.
    func saveProgressIfDue(at playhead: Double) {
        guard Date().timeIntervalSince(lastSavedAt) >= Self.progressSaveInterval else { return }
        lastSavedAt = .now
        saveProgress(at: playhead)
    }

    /// Persists `playhead` together with the item duration when it is known.
    ///
    /// The position is stored as it is, even when the Kit's ``PlaybackProgress/isResumable`` would
    /// refuse it: the detail screen decides whether to offer «Продолжить», and an unfinished episode
    /// keeps an honest record of where it stopped.
    func saveProgress(at playhead: Double) {
        guard let progress = progress(at: playhead) else { return }
        let store = progressStore
        Task {
            await store.save(progress)
        }
        feedProgressSync(progress, at: playhead)
        Self.logger.debug("Saved progress at \(playhead, privacy: .public)s")
    }

    /// Writes the final position and returns once the store holds it.
    ///
    /// Nothing is remembered here that the store does not have: a write that fails or never runs leaves the
    /// previous record in place, and the release screen keeps showing what is really stored.
    ///
    /// The announcement is sent only from here — the awaited write on the way out — and not from the periodic
    /// save: «Продолжить просмотр» on «Медиатека» must re-read the store when the viewer is back, and a
    /// notification every five seconds during playback would only make the library work behind the picture.
    func writeProgress(at playhead: Double) async {
        guard let progress = progress(at: playhead) else { return }
        await progressStore.save(progress)
        feedProgressSync(progress, at: playhead)
        Self.logger.debug("Saved progress at \(playhead, privacy: .public)s")
        NotificationCenter.default.post(name: .anitvPlaybackProgressChanged, object: nil)
    }

    /// Hands one locally saved record to the account queue, without waiting for it.
    ///
    /// The feed is the same for the periodic save and for the final one, because the queue already keeps the
    /// newest value per episode and will not send two writes inside its ten-second window: a second throttle
    /// here would only lose positions the queue would have delivered.
    ///
    /// - Parameters:
    ///   - progress: Record just written into the local store.
    ///   - playhead: Where playback was at that moment.
    private func feedProgressSync(_ progress: PlaybackProgress, at playhead: Double) {
        ProgressSyncService.shared.enqueue(progress, isWatched: hasFinishedEpisode(at: playhead))
    }

    /// Whether this write is the end of the episode.
    ///
    /// `AVPlayerItemDidPlayToEndTime` is the honest signal, and it is what ``hasReachedEnd`` remembers. But a
    /// viewer who leaves inside the credits never reaches the last frame, and the account would keep a resume
    /// point for an episode they effectively finished; so the position rule mirrors the Kit's own «credits are
    /// not resumable» distance (``PlaybackProgress/minimumRemainingSeconds``) and finishes the episode there
    /// too.
    ///
    /// - Parameter playhead: Position of the record being written.
    /// - Returns: `true` when the episode counts as watched.
    private func hasFinishedEpisode(at playhead: Double) -> Bool {
        if hasReachedEnd {
            return true
        }
        guard let duration = itemDuration() ?? request.episode.duration, duration > 0 else {
            return false
        }
        return duration - playhead < PlaybackProgress.minimumRemainingSeconds
    }

    /// Record of `playhead` for this episode, or `nil` when there is no position worth storing.
    ///
    /// The release's title, poster and the episode's ordinal travel with the position, so a stored record
    /// describes itself: a consumer that cannot reach the service still knows what the episode was. A record
    /// written by an older build carries `nil` for all three and still decodes.
    func progress(at playhead: Double) -> PlaybackProgress? {
        guard playhead.isFinite, playhead > 0 else { return nil }
        return PlaybackProgress(
            releaseAlias: request.releaseAlias,
            episodeID: request.episode.id,
            position: playhead,
            duration: itemDuration(),
            releaseTitle: request.releaseTitle,
            posterURL: request.info?.posterURL,
            episodeOrdinal: request.episode.ordinal
        )
    }

    /// Length of the current item, or `nil` while it is still indefinite.
    func itemDuration() -> Double? {
        guard let duration = player.currentItem?.duration, duration.isNumeric else { return nil }
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }
}
