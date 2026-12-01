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
///
/// Reading the track and tapping its frames are separate steps here, because they cost very different things:
/// reading is metadata, while a tap takes the picture a second time and must be off the item before it is
/// replaced (ADR 0059). The callers therefore ask for ``read(_:)`` first and reach for ``presentedRate(of:tap:)``
/// only when the track states no rate at all.
@MainActor
enum ItemFrameRate {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How long the frames are watched for, and how many are enough. Five intervals settle a median; the cap
    /// keeps a stalled picture from holding the request back.
    private static let sampleWindow: Duration = .milliseconds(2500)
    private static let sampleFrames = 8

    /// How long a freshly replaced item is given to present its first frame.
    private static let firstFrameWait: Duration = .seconds(2)

    /// What the item's own track says about the picture.
    struct Reading {
        /// Format description of the video track, what `AVDisplayCriteria` needs with the rate.
        let format: CMFormatDescription

        /// Rate the track states about itself, or `nil` when it states nothing — the usual case for these
        /// streams, whose playlist carries no `FRAME-RATE`.
        let statedRate: Float?
    }

    /// Reads the item's video track. Touches no video output: metadata only.
    ///
    /// - Parameter item: Item that is in the player; nothing is written to it.
    /// - Returns: The format and whatever rate the track states, or `nil` while the item has no usable track
    ///   yet — the caller retries, because an HLS playlist answers nothing for the first seconds.
    static func read(_ item: AVPlayerItem) async -> Reading? {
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
        let stated = await statedRate(of: track)
        logger.info(
            """
            Video track: rate=\(stated?.rate ?? 0, privacy: .public) \
            source=\(stated?.source ?? "none", privacy: .public) \
            formats=\(formats.count, privacy: .public)
            """
        )
        return Reading(format: format, statedRate: stated?.rate)
    }

    /// Rate the track states about itself, if it states one.
    ///
    /// - Parameter track: Video track of the item.
    /// - Returns: The rate and where it came from, or `nil` when the track carries neither a nominal rate nor
    ///   a frame length.
    private static func statedRate(of track: AVAssetTrack) async -> (rate: Float, source: String)? {
        let nominal = await (try? track.load(.nominalFrameRate)) ?? 0
        if nominal > 0 {
            return (nominal, "nominal")
        }
        let duration = await (try? track.load(.minFrameDuration)) ?? .invalid
        if duration.isNumeric, duration.seconds > 0 {
            return (1 / Float(duration.seconds), "minFrameDuration")
        }
        return nil
    }

    /// Frame rate of the frames the item actually presents, from the distance between their timestamps.
    ///
    /// The caller owns the tap: it is attached before this runs and removed afterwards, and the caller has
    /// already checked that the item is the one in the player. This step only reads.
    ///
    /// The first frame is waited for separately, and the owner's Apple TV is why: on a freshly replaced item
    /// the picture takes a moment to appear, and a sampling window that started immediately collected one
    /// frame and no interval at all, which read as "unmeasurable" and cost the screen its mode.
    ///
    /// - Parameters:
    ///   - item: Item the tap is attached to.
    ///   - tap: The tap the caller attached.
    /// - Returns: Measured rate, or 0 when the item showed too few frames — or lost its tap — before it could
    ///   be told.
    static func presentedRate(of item: AVPlayerItem, tap: FrameTap) async -> Float {
        var shownTimes: [CMTime] = []
        if let first = await firstFrameTime(tap, item) {
            shownTimes.append(first)
        }
        guard !shownTimes.isEmpty else {
            logger.info("Presented frames: none; too few to measure")
            return 0
        }
        let deadline = ContinuousClock.now.advanced(by: sampleWindow)
        while ContinuousClock.now < deadline, !Task.isCancelled, tap.isAttached {
            guard shownTimes.count < sampleFrames else { break }
            if let shown = tap.displayTime(of: item), shown != shownTimes.last {
                shownTimes.append(shown)
            }
            do {
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                break
            }
        }
        // 9…121 fps: anything outside that is a seek, a stall or a timestamp jump, not a frame interval.
        let gaps: [Double] = zip(shownTimes, shownTimes.dropFirst()).map { earlier, later in
            (later - earlier).seconds
        }
        let intervals: [Double] = gaps.filter { $0 > 1.0 / 121 && $0 < 1.0 / 9 }.sorted()
        guard intervals.count >= 3 else {
            logger.info("Presented frames: \(shownTimes.count, privacy: .public), too few to measure")
            return 0
        }
        return Float(1 / intervals[intervals.count / 2])
    }

    /// Waits for the first frame the item presents.
    ///
    /// - Parameters:
    ///   - tap: The tap the caller attached.
    ///   - item: Item that is playing.
    /// - Returns: Its presentation time, or `nil` when the picture did not start within ``firstFrameWait`` or
    ///   the tap went away underneath.
    private static func firstFrameTime(_ tap: FrameTap, _ item: AVPlayerItem) async -> CMTime? {
        let deadline = ContinuousClock.now.advanced(by: firstFrameWait)
        while ContinuousClock.now < deadline, !Task.isCancelled, tap.isAttached {
            if let shown = tap.displayTime(of: item) {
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
}
