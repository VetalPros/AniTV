import AniLibertyKit
import AVFoundation
import Foundation
import os

/// What the session is playing and how it moves between episodes: the quality of the item, the previous/next
/// neighbours and autoplay.
///
/// Split from ``PlayerModel`` so the session file keeps the lifecycle, progress and hint rules, while everything
/// that changes the item in the player lives here.
extension PlayerModel {
    // MARK: Episodes

    /// Whether the release has a playable episode before the current one.
    var canPlayPrevious: Bool {
        request.previousEpisode != nil
    }

    /// Whether the release has a playable episode after the current one.
    var canPlayNext: Bool {
        request.nextEpisode != nil
    }

    /// Starts the previous episode of the release, from its beginning.
    func playPrevious() {
        switchTo(request.previousEpisode)
    }

    /// Starts the next episode of the release, from its beginning.
    func playNext() {
        switchTo(request.nextEpisode)
    }

    /// Replaces the stream with `episode` without leaving the player.
    ///
    /// The player, the transport bar and the screen stay where they are; only the item changes, so the viewer
    /// sees the next episode rather than the detail screen and a second presentation. Everything that belongs
    /// to the old episode (its skip ranges, the hint, the playhead) is reset, and its position is written
    /// *before* the request is replaced — otherwise the progress of the new episode would be stored under the
    /// old episode's id.
    ///
    /// - Parameter episode: Episode to start; `nil` (first/last episode) does nothing.
    private func switchTo(_ episode: Episode?) {
        guard let episode, episode.id != request.episode.id else { return }
        let available = StreamResolver.sources(for: episode)
        // Keep the quality the viewer already picked when the new episode offers it; otherwise fall back to the
        // best one it has.
        guard let source = available.first(where: { $0.quality == selectedQuality }) ?? available.first,
              let next = request.request(for: episode)
        else {
            return
        }

        saveProgress(at: player.currentTime().seconds)
        hideHint()
        activeSkip = nil
        handledSegmentKey = nil
        playbackError = nil
        statusObservation?.invalidate()

        request = next
        sources = available
        selectedQuality = source.quality
        timecodes = TimecodeResolver.timecodes(for: episode)

        let item = AVPlayerItem(url: source.url)
        item.externalMetadata = PlayerMetadata.items(for: request, quality: source.quality)
        observeStatus(of: item)
        player.replaceCurrentItem(with: item)
        hasReachedEnd = false
        // Write the new episode's position on the first poll instead of five seconds later.
        lastSavedAt = .distantPast
        player.play()
        Self.logger.info(
            "Switched to episode \(episode.ordinal, privacy: .public) at \(source.quality.rawValue, privacy: .public)p"
        )
    }

    // MARK: Autoplay

    /// Listens for the real end of the item in the player and hands over to autoplay.
    ///
    /// `AVPlayerItemDidPlayToEndTime` is the one honest signal that the stream finished: it fires for the item
    /// that is actually in the player, at the real end of the real file, whatever the duration says. The item
    /// is checked by identity, so a late notification from an item that was already replaced cannot start
    /// another episode.
    func addEndObserver() {
        guard endObserver == nil else { return }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            MainActor.assumeIsolated {
                self?.handleEnd(of: item)
            }
        }
    }

    /// Autoplay policy applied to the end of the current item.
    ///
    /// - Parameter item: The item the notification came from; ignored unless it is the one in the player.
    private func handleEnd(of item: AVPlayerItem?) {
        guard let item, item === player.currentItem else { return }
        hasReachedEnd = true
        guard settings.autoplaysNextEpisode, let next = request.nextEpisode else {
            Self.logger.info("Episode ended; autoplay is off or the release has no next episode")
            return
        }
        Self.logger.info("Episode ended; starting episode \(next.ordinal, privacy: .public) automatically")
        switchTo(next)
    }

    // MARK: Start position

    /// Position the player should start at: the UI-test override when present, otherwise the request's.
    ///
    /// The opening/ending overrides resolve against this episode's own timecodes, so a test can watch a
    /// segment that starts twenty minutes into the episode without scrubbing there. The near-end override
    /// shortens the way to the real end without simulating it.
    var startPosition: TimeInterval? {
        if let seconds = PlayerTestOverrides.startAt() {
            return seconds
        }
        if let beforeEnd = positionBeforeEnd() {
            return beforeEnd
        }
        if PlayerTestOverrides.startsAtOpening() {
            return timecodes.first { $0.kind == .opening }.map { $0.start + 2 } ?? request.startAt
        }
        if PlayerTestOverrides.startsAtEnding() {
            return timecodes.first { $0.kind == .ending }.map { $0.start + 2 } ?? request.startAt
        }
        return request.startAt
    }

    /// Position a near-end test starts from, or `nil` when the override is absent or the duration is unknown.
    private func positionBeforeEnd() -> TimeInterval? {
        guard let tail = PlayerTestOverrides.startNearEnd(),
              let duration = request.episode.duration,
              duration > tail
        else {
            return nil
        }
        return duration - tail
    }
}
