import AVFoundation
import os

/// What an `AVPlayerItem` says about its own picture: the video format, and the rate it plays at.
///
/// The asset is not the answer. An AniLiberty stream is an HLS **media** playlist with absolute MPEG-TS
/// segments, and `AVURLAsset.loadTracks(withMediaType: .video)` returns nothing for it — verified in the
/// tvOS 27.2 simulator against a real 1080p stream, where the picture played while the asset still reported
/// no tracks. What does exist is ``AVPlayerItem/tracks``, once the item is ready, and its video
/// `assetTrack` carries the format description.
///
/// The rate is worse. That track reports `nominalFrameRate` 0 and `minFrameDuration` not-a-number, because
/// the playlist carries no `FRAME-RATE`; `AVPlayerItemTrack.currentVideoFrameRate` does answer but is an
/// average of playback so far (6.0 while starting, 24.49 later — 2 % off, which is too much to snap to a
/// broadcast rate). The frames themselves are the only exact source: consecutive ones are 1/23.976 s apart,
/// and their presentation timestamps say so. So the rate has three sources, tried in order of certainty.
@MainActor
enum ItemFrameRate {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How long the frames are watched for, and how many are enough. Five intervals settle a median; the cap
    /// keeps a stalled picture from holding the request back.
    private static let sampleWindow: Duration = .milliseconds(2500)
    private static let sampleFrames = 8

    /// How long a freshly replaced item is given to present its first frame.
    private static let firstFrameWait: Duration = .seconds(2)

    /// Measures the item's video track.
    ///
    /// - Parameter item: Item that is in the player; nothing is written to it, the frame tap is removed again.
    /// - Returns: The rate and the format description of the video track, or `nil` while the item has no
    ///   usable track yet — the caller retries, because an HLS playlist answers nothing for the first seconds.
    static func measure(_ item: AVPlayerItem) async -> (rate: Float, format: CMFormatDescription)? {
        guard let itemTrack = item.tracks.first(where: { $0.assetTrack?.mediaType == .video }),
              let track = itemTrack.assetTrack
        else {
            logger.info("No video track in the item yet")
            return nil
        }
        let formats = await (try? track.load(.formatDescriptions)) ?? []
        guard let format = formats.first else {
            logger.info("Video track without a format description yet")
            return nil
        }
        var rate = await (try? track.load(.nominalFrameRate)) ?? 0
        var source = "nominal"
        if rate <= 0 {
            let duration = await (try? track.load(.minFrameDuration)) ?? .invalid
            if duration.isNumeric, duration.seconds > 0 {
                rate = 1 / Float(duration.seconds)
                source = "minFrameDuration"
            }
        }
        if rate <= 0 {
            rate = await presentedRate(of: item)
            source = "presentation"
        }
        logger.info(
            "Video track: rate=\(rate, privacy: .public) source=\(source, privacy: .public) formats=\(formats.count, privacy: .public)"
        )
        return rate > 0 ? (rate, format) : nil
    }

    /// Frame rate of the frames the item actually presents, from the distance between their timestamps.
    ///
    /// The tap lives for a moment and is removed: it is a measurement, not a renderer. Asking for the frames
    /// in a bi-planar format keeps the copy cheap; the pixel data itself is never read.
    ///
    /// The first frame is waited for separately, and the owner's Apple TV is why: on a freshly replaced item
    /// the picture takes a moment to appear, and a sampling window that started immediately collected one
    /// frame and no interval at all, which read as "unmeasurable" and cost the screen its mode.
    ///
    /// - Parameter item: Item that is playing.
    /// - Returns: Measured rate, or 0 when the item showed too few frames to tell.
    private static func presentedRate(of item: AVPlayerItem) async -> Float {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: CVPixelBufferAttributes(rawAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ]))
        item.add(output)
        defer { item.remove(output) }
        var shownTimes: [CMTime] = []
        if let first = await firstFrameTime(output, item) {
            shownTimes.append(first)
        }
        guard !shownTimes.isEmpty else {
            logger.info("Presented frames: none; too few to measure")
            return 0
        }
        let deadline = ContinuousClock.now.advanced(by: sampleWindow)
        while ContinuousClock.now < deadline, shownTimes.count < sampleFrames, !Task.isCancelled {
            if let shown = frameTime(output, item), shown != shownTimes.last {
                shownTimes.append(shown)
            }
            do {
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                break
            }
        }
        // 9…121 fps: anything outside that is a seek, a stall or a timestamp jump, not a frame interval.
        let intervals = zip(shownTimes, shownTimes.dropFirst())
            .map { ($1 - $0).seconds }
            .filter { $0 > 1.0 / 121 && $0 < 1.0 / 9 }
            .sorted()
        guard intervals.count >= 3 else {
            logger.info("Presented frames: \(shownTimes.count, privacy: .public), too few to measure")
            return 0
        }
        return Float(1 / intervals[intervals.count / 2])
    }

    /// Waits for the first frame the item presents.
    ///
    /// - Parameters:
    ///   - output: The frame tap.
    ///   - item: Item that is playing.
    /// - Returns: Its presentation time, or `nil` when the picture did not start within ``firstFrameWait``.
    private static func firstFrameTime(
        _ output: AVPlayerItemVideoOutput,
        _ item: AVPlayerItem
    ) async -> CMTime? {
        let deadline = ContinuousClock.now.advanced(by: firstFrameWait)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            if let shown = frameTime(output, item) {
                return shown
            }
            do {
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                return nil
            }
        }
        return nil
    }

    /// Presentation time of the frame available for the playhead, if there is one.
    ///
    /// - Parameters:
    ///   - output: The frame tap.
    ///   - item: Item that is playing.
    /// - Returns: When the frame is shown, or `nil` when nothing is available at the moment.
    private static func frameTime(_ output: AVPlayerItemVideoOutput, _ item: AVPlayerItem) -> CMTime? {
        let frame = output.pixelBufferAndDisplayTime(forItemTime: item.currentTime())
        guard frame.pixelBuffer != nil, frame.itemTimeForDisplay.isValid else { return nil }
        return frame.itemTimeForDisplay
    }
}
