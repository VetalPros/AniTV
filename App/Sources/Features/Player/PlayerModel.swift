import AniLibertyKit
import AVFoundation
import Foundation
import Observation
import os

/// Owns the `AVPlayer` for one playback session: skip-intro detection, episode switching, autoplay,
/// failure surfacing and teardown. Playback *resolution* already happened on the detail screen, so this
/// type never talks to the network and never builds URLs from scratch: switching to a neighbouring
/// episode reuses the episode list the request carries.
@MainActor
@Observable
final class PlayerModel {
    static let logger = Logger(subsystem: "tv.anitv.client", category: "Player")

    /// Playhead polling cadence. Half a second is the coarsest interval that still hides an intro
    /// within a comfortable margin of its first frame.
    static let playheadInterval = CMTime(seconds: 0.5, preferredTimescale: 600)

    /// How long the pill counts down before it skips by itself: with the setting on the pill *is* the decision,
    /// so five seconds; with it off the pill is an offer, and ten seconds are long enough to reach «Смотреть».
    static let autoSkipCountdown: TimeInterval = 5
    static let manualSkipCountdown: TimeInterval = 10

    /// Cadence of the countdown. Ten steps a second read as a smooth ring without waking the view at display
    /// rate; the step is only taken while the picture is actually playing, so a pause freezes the ring.
    static let countdownTick: Duration = .milliseconds(100)

    /// Seconds taken off the countdown per tick; must match ``countdownTick``.
    static let countdownStep: TimeInterval = 0.1

    /// How often the position is persisted while playback runs. Five seconds is short enough to
    /// survive a crash and long enough not to write on every poll.
    static let progressSaveInterval: TimeInterval = 5

    /// The episode in the player and the release's playable list it is switched from.
    var request: PlaybackRequest
    let player: AVPlayer

    /// Every quality the episode offers, best first. Switching replaces the item instead of
    /// starting a new session, so the playhead survives it.
    var sources: [PlaybackSource]

    /// Quality of the item currently in the player; starts as the one the detail screen resolved.
    var selectedQuality: StreamQuality

    /// Whether the stream in the player has reached its end and no episode replaced it.
    ///
    /// Autoplay decides what happens at that moment; the flag also lets a UI test tell "the episode
    /// ended and nothing followed" from "the episode simply has not ended yet".
    var hasReachedEnd = false

    /// The skip segment the playhead currently sits inside, or `nil` when no button should exist.
    var activeSkip: SkipTimecode?

    /// What the primary pill offers for a segment.
    enum SkipAction: Equatable {
        /// Seek past the segment and keep playing what follows.
        case skip(SkipTimecode)
        /// The ending runs into the end of the file: play the next episode instead.
        case nextEpisode
    }

    /// The pill (or pair of pills) on screen right now, or `nil` when none should exist.
    ///
    /// One hint at a time: it appears when the playhead enters a segment, counts down for the whole of that
    /// segment and then either acts by itself or disappears. Nothing brings a hint back for the same segment
    /// once it was pressed, watched or expired — not a seek, not a re-poll.
    struct SkipHint: Equatable {
        /// What the skip pill does.
        var action: SkipAction
        /// Whether «Смотреть» is part of the offer.
        var offersWatch: Bool
        /// Whether «Смотреть» sits on the left. That pill also holds focus when the offer appears — the owner's
        /// rule: with auto-skip on it is «Смотреть», so the viewer can still choose to watch; with it off it is
        /// «Пропустить», so the offer is one press away.
        var watchLeads: Bool
        /// Whether the countdown acts at zero. On the segment copes with itself; off it was only an offer.
        var skipsAtZero: Bool
        /// Length of the countdown in seconds, `nil` for an offer that does not expire.
        var total: TimeInterval?
        /// Seconds left on the countdown, `nil` for an offer that does not expire.
        var remaining: TimeInterval?
    }

    var hint: SkipHint?

    /// Settings read once when playback starts.
    ///
    /// Changing them in another tab while the player is open is deliberately out of scope: the player would
    /// have to re-evaluate a segment it has already passed.
    @ObservationIgnored let settings: PlaybackSettings

    /// Countdown lengths this session uses: the production pair, or a shortened one in a UI test.
    @ObservationIgnored let autoSkipCountdownLength: TimeInterval
    @ObservationIgnored let manualSkipCountdownLength: TimeInterval

    /// Segment whose hint already had its turn (pressed, watched, expired, or auto-skipped).
    @ObservationIgnored var handledSegmentKey: String?

    /// Segment the pill on screen belongs to; `nil` for the next-episode offer, which hangs off no segment.
    @ObservationIgnored var hintSegment: SkipTimecode?

    /// Task that advances the countdown while the picture is playing.
    @ObservationIgnored var countdownTask: Task<Void, Never>?

    /// Localised player failure (technical cause kept separate from UI copy). `nil` while healthy.
    var playbackError: String?

    /// Every skippable range of the current episode, resolved when it is put in the player.
    @ObservationIgnored var timecodes: [SkipTimecode]

    /// Where the position is persisted; injected so tests and previews can use a fake.
    @ObservationIgnored let progressStore: PlaybackProgressStoring

    /// When the position was written last, so the periodic observer writes at most every
    /// ``progressSaveInterval`` seconds.
    @ObservationIgnored var lastSavedAt = Date.distantPast

    /// Set once the session has been torn down, so a second ``stop()`` cannot write again.
    @ObservationIgnored private var hasStopped = false

    /// Last playhead the periodic observer saw, so a seek can be told from ordinary playback in the log.
    @ObservationIgnored var lastObservedPlayhead: Double?

    @ObservationIgnored var timeObserver: Any?
    @ObservationIgnored var statusObservation: NSKeyValueObservation?
    @ObservationIgnored var endObserver: NSObjectProtocol?

    init(
        request: PlaybackRequest,
        progressStore: PlaybackProgressStoring = PlaybackProgressStore(),
        settings: PlaybackSettings? = nil
    ) {
        self.request = request
        self.progressStore = progressStore
        // The settings are read once, when the session is created; the caller passes what it loaded.
        self.settings = settings ?? PlaybackSettings.defaults
        if let override = PlayerTestOverrides.skipCountdown() {
            // One argument shortens both scenarios and keeps their 5 : 10 ratio.
            autoSkipCountdownLength = override
            manualSkipCountdownLength = override * 2
        } else {
            autoSkipCountdownLength = Self.autoSkipCountdown
            manualSkipCountdownLength = Self.manualSkipCountdown
        }
        sources = StreamResolver.sources(for: request.episode)
        selectedQuality = request.source.quality
        let item = AVPlayerItem(url: request.source.url)
        // tvOS carries the info-panel metadata on the item, not on the view controller.
        item.externalMetadata = PlayerMetadata.items(for: request, quality: request.source.quality)
        timecodes = TimecodeResolver.timecodes(for: request.episode)
        player = DisplaySafePlayer(playerItem: item)
        player.allowsExternalPlayback = false
        player.actionAtItemEnd = .pause
        observeStatus(of: item)
    }

    // MARK: Quality

    /// Replaces the stream with the same episode rendered at `quality`, keeping the playhead and
    /// re-deriving the skip-intro state from it.
    func selectQuality(_ quality: StreamQuality) {
        guard quality != selectedQuality,
              let source = sources.first(where: { $0.quality == quality })
        else {
            return
        }
        let playhead = player.currentTime()
        let item = AVPlayerItem(url: source.url)
        item.externalMetadata = PlayerMetadata.items(for: request, quality: quality)
        statusObservation?.invalidate()
        observeStatus(of: item)
        player.replaceCurrentItem(with: item)
        player.seek(to: playhead, toleranceBefore: .zero, toleranceAfter: .zero)
        selectedQuality = quality
        // The periodic observer re-derives this half a second later anyway; doing it here keeps the
        // skip button from showing the state of the previous item in between.
        updateSkip(for: playhead.seconds)
        player.play()
        Self.logger.info("Switched to \(quality.rawValue, privacy: .public)p at \(playhead.seconds, privacy: .public)s")
    }

    // MARK: Lifecycle

    func start() {
        addPlayheadObserver()
        addEndObserver()
        if let startAt = startPosition, startAt > 0 {
            player.seek(
                to: CMTime(seconds: startAt, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            // No skip check here: a seek is asynchronous, and the playhead still reads the old position for a
            // moment. Asking now offered a segment the seek was about to leave, and the first poll hid it
            // again — a pill that blinks. The half-second poll raises the pill once the seek has landed.
            Self.logger.info("Resuming at \(startAt, privacy: .public)s")
        }
        player.play()
        Self.logger.info("Playback started at \(self.selectedQuality.rawValue, privacy: .public)p")
    }

    /// Stops the session and writes the final position.
    ///
    /// The last write is **awaited**: the release screen reads the progress the moment this cover is gone, and
    /// a fire-and-forget write can land after that read — «Продолжить» then stays hidden until the screen is
    /// opened again. Periodic writes during playback stay fire-and-forget, and a second call does nothing.
    func stop() async {
        guard !hasStopped else { return }
        hasStopped = true
        // Persist before tearing the player down: the last periodic save can be seconds behind, and a
        // viewer who leaves right after rewinding would otherwise lose the position.
        await writeProgress(at: player.currentTime().seconds)
        teardown()
    }

    private func teardown() {
        player.pause()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        countdownTask?.cancel()
        countdownTask = nil
        hint = nil
        hintSegment = nil
        Self.logger.info("Playback stopped")
    }

    // MARK: Failure handling

    /// `AVPlayerItem.status` changes on a framework thread, hence the hop back to the main actor.
    func observeStatus(of item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let description = item.error?.localizedDescription
            Task { @MainActor in
                self?.surface(error: description)
            }
        }
    }

    private func surface(error description: String?) {
        guard playbackError == nil else { return }
        playbackError = description
        player.pause()
        Self.logger.error(
            "Playback failed: \(description ?? "unknown cause", privacy: .public)"
        )
    }
}
