import AniLibertyKit
import AVFoundation
import os

/// Gets the stream's frame rate from its PES timestamps, without touching the video pipeline.
///
/// The frame tap of ADR 0059 is gone, SPS carries no VUI timing, and `currentVideoFrameRate` is a ramping,
/// jittery average. The rate therefore comes from ``PESRateProbe``, which reads the first PES headers of the
/// first media segment; this type pairs it with the video track's format description, which
/// `AVDisplayCriteria` needs beside the rate.
///
/// The read starts as soon as the item is applied — the probe does not need the picture to be playing — and
/// reports at most one rate for the item. The callbacks are the only way out: this type never touches the
/// display.
@MainActor
final class FrameRateReader {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How long the item's video track may take to publish its format description.
    private static let formatTimeout = Duration.seconds(7)

    /// Item being read.
    private var item: AVPlayerItem?

    /// Whether the viewer's switch is on. Off means no request and no network read at all.
    private var matchesFrameRate = true

    /// The read in flight, cancelled as soon as another item takes over.
    private var task: Task<Void, Never>?

    /// Called with a finished measurement: the normalised rate, the format it belongs to and its source.
    var onMeasured: ((_ rate: Float, _ format: CMFormatDescription, _ source: String) -> Void)?

    /// Called when the stream gave no rate. Nothing is written to the screen in that case.
    var onUnknownRate: (() -> Void)?

    /// Whether a read is in flight.
    var isReading: Bool {
        task != nil
    }

    /// Mirrors the viewer's switch.
    ///
    /// - Parameter matches: Whether «Согласовывать частоту кадров» is on.
    func setMatchesFrameRate(_ matches: Bool) {
        guard matches != matchesFrameRate else { return }
        matchesFrameRate = matches
        if !matches {
            stop()
        }
    }

    /// Reads the rate for `newItem`, replacing whatever was being read.
    ///
    /// - Parameter newItem: Item that is in the player; the caller has already checked the switch is on.
    func follow(_ newItem: AVPlayerItem) {
        stop()
        item = newItem
        guard matchesFrameRate, let url = (newItem.asset as? AVURLAsset)?.url else { return }
        Self.logger.info("Following a new item; reading the rate from its PES timestamps")
        task = Task { [weak self] in
            await self?.read(newItem, url: url)
        }
    }

    /// Cancels the read. Nothing of this type is left behind when it returns.
    func stop() {
        task?.cancel()
        task = nil
    }

    // MARK: - Reading

    /// Runs the PES probe and the format read together, then reports what both answered.
    ///
    /// - Parameters:
    ///   - candidate: Item the read was started for; checked by identity after every suspension.
    ///   - url: Playlist the item plays.
    private func read(_ candidate: AVPlayerItem, url: URL) async {
        async let measurement = PESRateProbe.shared.measurement(for: url)
        let format = await Self.videoFormat(of: candidate)
        let measured = await measurement
        guard !Task.isCancelled, item === candidate, matchesFrameRate else { return }
        task = nil
        guard let measured, let format else {
            Self.logger.info("No PES rate or no video format; nothing is written")
            onUnknownRate?()
            return
        }
        Self.logger.info(
            "Measured \(measured.rate, privacy: .public) fps from PES DTS at \(measured.steps, privacy: .public) steps"
        )
        onMeasured?(measured.rate, format, "PES DTS")
    }

    /// The video track's format description, once the item publishes one.
    ///
    /// - Parameter item: Item that is in the player.
    /// - Returns: Its first video format description, or `nil` when it never appears in time.
    private static func videoFormat(of item: AVPlayerItem) async -> CMFormatDescription? {
        let deadline = ContinuousClock.now.advanced(by: formatTimeout)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.assetTrack
            if let track, let formats = try? await track.load(.formatDescriptions), let format = formats.first {
                return format
            }
            try? await Task.sleep(for: Self.formatRetryDelay)
        }
        return nil
    }

    /// Time between two attempts to read the video format.
    private static let formatRetryDelay = Duration.milliseconds(200)
}
