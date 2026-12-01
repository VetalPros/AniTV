import AniLibertyKit
import AVFoundation
import os

/// Measures the frame rate of the item in the player.
///
/// This is the only place in the app that touches the video pipeline, and the reason the owner's Apple TV
/// restarted on every episode change (ADR 0059). The tap it may attach is a second consumer of the picture, so
/// it is bounded on four sides:
///
/// - with the viewer's switch off nothing happens here at all — no track read, no tap;
/// - a tap is attached only to the item that is `player.currentItem`;
/// - a tap is taken off *before* the item is replaced (``DisplaySafePlayer`` calls ``stop()`` synchronously from
///   `replaceCurrentItem(with:)`), never after AVPlayer has detached it;
/// - a rate this session already measured for the same release and quality is reused, so an episode change
///   normally never taps anything.
///
/// The callbacks are the only way out: this type reports what it found and never touches the display.
@MainActor
final class FrameRateReader {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How often the video track is read before the stream is called trackless.
    ///
    /// Six seconds: long enough for a slow start on a busy network, short enough not to keep a task alive for a
    /// stream that will never report a rate. The read is cheap and writes nothing until it succeeds.
    private static let trackAttempts = 24

    /// Time between two track reads.
    private static let trackRetryDelay = Duration.milliseconds(250)

    /// Total time spent trying to measure a new item before the screen is left alone.
    private static let measureTimeout = Duration.seconds(20)

    /// How many taps one item may cost.
    ///
    /// The first is the measurement. The second exists for a picture that was not up yet when the first one ran.
    /// More than that is a storm on the video pipeline, which is what took the box down — a stream that showed
    /// no frames twice is left unmeasured.
    private static let frameTapsPerItem = 2

    /// Player whose item is followed. Weak: this type never extends the player's life, and "is the item still
    /// the current one" has to come from the player itself.
    private weak var player: AVPlayer?

    /// Item being measured.
    private var item: AVPlayerItem?

    /// The one tap this app ever attaches.
    private let tap = FrameTap()

    /// What this playback session already measured, and whether a tap may be attached at all.
    private var session = FrameRateSession()

    /// Whether the viewer's switch is on. Off means the video pipeline is not touched.
    private var matchesFrameRate = true

    /// How many taps the item being measured already cost.
    private var tapsForItem = 0

    /// The read in flight, cancelled as soon as another item takes over.
    private var task: Task<Void, Never>?

    /// Called with a finished measurement: rate, the format it belongs to, where it came from, which read.
    var onMeasured: ((_ rate: Float, _ format: CMFormatDescription, _ source: String, _ attempt: Int) -> Void)?

    /// Called when the stream never gave a usable rate.
    var onNoTrack: (() -> Void)?

    /// Whether a read is in flight.
    var isReading: Bool {
        task != nil
    }

    /// Mirrors the viewer's switch.
    ///
    /// Turning it off stops everything already running: the read is cancelled and its tap is taken off, so the
    /// switch is a safe mode and not just a preference.
    ///
    /// - Parameter matches: Whether «Согласовывать частоту кадров» is on.
    func setMatchesFrameRate(_ matches: Bool) {
        guard matches != matchesFrameRate else { return }
        matchesFrameRate = matches
        if !matches {
            stop()
        }
    }

    /// Measures `newItem`, replacing whatever was being read.
    ///
    /// - Parameters:
    ///   - newItem: Item that is in the player; the caller has already checked the switch is on.
    ///   - player: The player it is in.
    func follow(_ newItem: AVPlayerItem, in player: AVPlayer) {
        stop()
        self.player = player
        item = newItem
        tapsForItem = 0
        guard matchesFrameRate else { return }
        Self.logger.info("Following a new item; reading its video track")
        task = Task { [weak self] in
            await self?.read(newItem)
        }
    }

    /// Cancels the read and takes the tap off, synchronously.
    ///
    /// Called before an item is replaced, when the switch is turned off and when the player is torn down. Nothing
    /// of this type is left on a live item when it returns.
    func stop() {
        task?.cancel()
        task = nil
        tap.remove()
        session.releaseFrameTap()
    }

    // MARK: - Measuring

    /// Reads the video track, retrying while the stream has none to give, then reports what it measured.
    ///
    /// Retrying is not politeness: an HLS media playlist has no track at all until it has been parsed, and the
    /// first read — the one the player makes from `viewDidAppear` — answers "nothing" on a stream that is
    /// perfectly fine two seconds later. That single unanswered read is why no build ever switched.
    ///
    /// The track is read before anything is tapped, and this session's own measurement is used when it has one:
    /// an episode of the release already measured at this quality never reaches the tap at all.
    ///
    /// - Parameter candidate: Item the read was started for; checked by identity after every suspension.
    private func read(_ candidate: AVPlayerItem) async {
        var attempts = 0
        let deadline = ContinuousClock.now.advanced(by: Self.measureTimeout)
        for attempt in 1 ... Self.trackAttempts {
            guard !Task.isCancelled, item === candidate, matchesFrameRate else { return }
            attempts = attempt
            if let reading = await ItemFrameRate.read(candidate) {
                guard !Task.isCancelled, item === candidate, matchesFrameRate else { return }
                let stated = reading.statedRate
                if let rate = stated ?? cachedRate(for: candidate) {
                    // A rate the track states itself is as good for the session as a measured one: the next
                    // episode of the same release and quality need not be read again either.
                    if stated != nil, let url = streamURL(of: candidate) {
                        session.remember(rate, forStreamAt: url)
                    }
                    let source = stated == nil ? "session cache" : "track"
                    finish(rate: rate, format: reading.format, source: source, attempt: attempt)
                    return
                }
                let measured = await tappedRate(of: candidate)
                guard !Task.isCancelled, item === candidate else { return }
                if measured > 0 {
                    if let url = streamURL(of: candidate) {
                        session.remember(measured, forStreamAt: url)
                    }
                    finish(rate: measured, format: reading.format, source: "presentation", attempt: attempt)
                    return
                }
            }
            guard ContinuousClock.now < deadline else { break }
            do {
                try await Task.sleep(for: Self.trackRetryDelay)
            } catch {
                return
            }
        }
        guard !Task.isCancelled, item === candidate else { return }
        task = nil
        Self.logger.info("No usable video track after \(attempts) reads; the screen is left alone")
        onNoTrack?()
    }

    /// Measures the rate from the frames the item presents, if the video pipeline may be touched at all.
    ///
    /// Every rule that keeps the box alive is checked here, in one place: the viewer's switch is on, the item is
    /// the one in the player, no other tap is open, and this item has not spent its two.
    ///
    /// - Parameter candidate: Item that is in the player.
    /// - Returns: The rate, or 0 when no tap could be made or the frames said nothing.
    private func tappedRate(of candidate: AVPlayerItem) async -> Float {
        guard tapsForItem < Self.frameTapsPerItem,
              session.reserveFrameTap(
                  matchesDisplayFrameRate: matchesFrameRate,
                  itemIsCurrent: player?.currentItem === candidate
              )
        else {
            return 0
        }
        tapsForItem += 1
        tap.attach(to: candidate)
        defer {
            // The tap goes back as soon as it answered, whatever it answered: nothing of this type may be left
            // on a live item once the measurement is over.
            tap.remove()
            session.releaseFrameTap()
        }
        Self.logger.info(
            """
            Tapping the presented frames: tap \(self.tapsForItem, privacy: .public) \
            of \(Self.frameTapsPerItem, privacy: .public)
            """
        )
        return await ItemFrameRate.presentedRate(of: candidate, tap: tap)
    }

    /// Reports a measurement and ends the read.
    ///
    /// - Parameters:
    ///   - rate: Frames per second measured from the video.
    ///   - format: Format description of the video track it was measured on.
    ///   - source: Where the rate came from, for the log line.
    ///   - attempt: Which read produced it, for the log line.
    private func finish(rate: Float, format: CMFormatDescription, source: String, attempt: Int) {
        task = nil
        Self.logger.info(
            "Measured \(rate, privacy: .public) fps from \(source, privacy: .public) at attempt \(attempt)"
        )
        onMeasured?(rate, format, source, attempt)
    }

    /// Rate this session already measured for the item's stream, when it measured one.
    ///
    /// - Parameter candidate: Item that is in the player.
    /// - Returns: The rate, or `nil` for a stream this session has not measured.
    private func cachedRate(for candidate: AVPlayerItem) -> Float? {
        guard let url = streamURL(of: candidate) else { return nil }
        return session.measuredRate(forStreamAt: url)
    }

    /// Playlist the item plays, when its asset is a URL asset.
    ///
    /// - Parameter candidate: Item that is in the player.
    /// - Returns: The playlist URL, or `nil` for an asset that is not one.
    private func streamURL(of candidate: AVPlayerItem) -> URL? {
        (candidate.asset as? AVURLAsset)?.url
    }
}
