import AniLibertyKit
import Foundation

/// Where «Смотреть» and «Продолжить» lead once episode order is taken into account.
///
/// The store answers the newest **resumable** record of a release, but it does not know how long the
/// release is. Episode order lives here, next to the loaded ``Release``: a finished episode moves
/// «Смотреть» to the next one, and a pause that the viewer left behind must not be offered as
/// «Продолжить».
extension ReleaseDetailViewModel {
    /// First playable episode after the furthest episode watched to the end.
    ///
    /// This is where «Смотреть» (and therefore the episode panel) starts after the viewer finishes an
    /// episode and comes back: the next one, not the first one. When the furthest finished episode is
    /// the last of the release there is nowhere to move, so the caller keeps the previous behaviour.
    ///
    /// - Parameter records: Every record of the release, keyed by episode id.
    /// - Returns: The next playable episode, or `nil` when there is none.
    func continuationEpisode(for records: [UUID: PlaybackProgress]) -> Episode? {
        guard let release,
              let furthest = furthestRecord(in: records, of: release),
              furthest.isFinished,
              let index = episodeIndex(of: furthest, in: release.episodes)
        else {
            return nil
        }
        return release.episodes[(index + 1)...].first { StreamResolver.preferredSource(for: $0) != nil }
    }

    /// The record «Продолжить» should use, or `nil` when there is nothing to resume.
    ///
    /// A real pause is kept even when a later episode was also finished, as long as the pause is what
    /// the viewer did last. When the furthest episode was finished **after** the pause, the viewer
    /// moved on rather than back: the pause is not a continuation and «Продолжить» must not appear for
    /// it. A release with no resumable record keeps the store's answer (`nil`).
    ///
    /// - Parameters:
    ///   - stored: The store's newest resumable record.
    ///   - records: Every record of the release, keyed by episode id.
    /// - Returns: The record «Продолжить» should use, or `nil`.
    func resumeTarget(
        _ stored: PlaybackProgress?,
        records: [UUID: PlaybackProgress]
    ) -> PlaybackProgress? {
        guard let stored,
              let release,
              let furthest = furthestRecord(in: records, of: release),
              furthest.isFinished
        else {
            return stored
        }
        return furthest.updatedAt > stored.updatedAt ? nil : stored
    }

    /// The recorded episode that comes last in broadcast order.
    private func furthestRecord(
        in records: [UUID: PlaybackProgress],
        of release: Release
    ) -> PlaybackProgress? {
        records.values.max { lhs, rhs in
            let left = episodeIndex(of: lhs, in: release.episodes) ?? -1
            let right = episodeIndex(of: rhs, in: release.episodes) ?? -1
            return left < right
        }
    }

    /// The episode a stored record names.
    ///
    /// The identifier is authoritative. The stored ordinal is the fallback for a record whose episode
    /// the release no longer publishes under that id (a re-uploaded episode) — without it «Продолжить»
    /// would be offered for nothing at all.
    ///
    /// - Parameter progress: Stored record of one episode.
    /// - Returns: The matching episode of the loaded release, or `nil`.
    func episode(for progress: PlaybackProgress) -> Episode? {
        guard let release else {
            return nil
        }
        if let episode = release.episodes.first(where: { $0.id == progress.episodeID }) {
            return episode
        }
        guard let ordinal = progress.episodeOrdinal else {
            return nil
        }
        return release.episodes.first { $0.ordinal == ordinal }
    }

    /// Position of a record's episode in the release's broadcast order.
    ///
    /// The id is authoritative; the stored ordinal is the fallback for a record written before the
    /// episode list arrived.
    private func episodeIndex(of progress: PlaybackProgress, in episodes: [Episode]) -> Int? {
        if let index = episodes.firstIndex(where: { $0.id == progress.episodeID }) {
            return index
        }
        guard let ordinal = progress.episodeOrdinal else {
            return nil
        }
        return episodes.firstIndex { $0.ordinal == ordinal }
    }
}
