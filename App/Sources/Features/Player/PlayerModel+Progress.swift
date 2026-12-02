import AniLibertyKit
import Foundation

/// Where the player keeps its position: the periodic writes of a running episode and the final one on the way
/// out, which is awaited because the release screen reads the progress as soon as the player is gone.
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
        Self.logger.debug("Saved progress at \(playhead, privacy: .public)s")
        NotificationCenter.default.post(name: .anitvPlaybackProgressChanged, object: nil)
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
