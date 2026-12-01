import Foundation

/// Frame rate of an H.264 stream measured from the PES timestamps inside its MPEG-TS segments.
///
/// The SPS of AniLiberty's streams carries no VUI timing (`timing_info_present_flag = 0`, verified on 480p, 720p
/// and 1080p of two releases on 2026-12-02), and `AVPlayerItemTrack.currentVideoFrameRate` is a running average
/// that ramps and jitters by ±2.5 %, wider than the gap between broadcast rates. The one exact, cheap source is
/// the segment itself: every video PES header carries PTS/DTS in 90 kHz units, and the distance between
/// consecutive DTS values is the frame duration. On the recorded 1080p segment that distance is 3754 ticks,
/// i.e. 23.974427 fps — the same number the frame tap used to measure.
///
/// The parser is pure and asynchronous only to keep the call shape uniform: it takes the first bytes of a
/// segment, never the network. The caller decides how much to download (10–20 steps are enough, ~300 KB).
///
/// The result is normalised through ``FrameRateMatching``; a stream whose steps do not agree, or whose median
/// lands between broadcast families, yields `nil` and the screen is left alone.
public enum PESFrameRate {
    /// A measured rate and how many frame intervals it rests on.
    public struct Measurement: Sendable, Equatable {
        /// Normalised broadcast rate, e.g. `23.976`.
        public let rate: Float
        /// Intervals that survived the double-step and outlier filter.
        public let steps: Int
    }

    /// Number of timestamped PES headers required before a rate means anything.
    private static let minimumTimestamps = 5

    /// Number of surviving intervals required before a rate is reported.
    private static let minimumSteps = 4

    /// A step this much away from the rough median is a 2–3 frame jump or a discontinuity, not a frame.
    private static let acceptedSpread: Double = 0.25

    /// Measures the rate in `data`, the first bytes of one media segment.
    ///
    /// - Parameter data: MPEG-TS bytes, 188-byte packets, starting at a packet boundary.
    /// - Returns: The normalised rate with its step count, or `nil` when the bytes carry no usable timing.
    public static func measure(from data: Data) async -> Measurement? {
        let timestamps = dtsTimestamps(in: data)
        guard timestamps.count >= minimumTimestamps else { return nil }

        var deltas: [Int64] = []
        for (earlier, later) in zip(timestamps, timestamps.dropFirst()) {
            var delta = later - earlier
            if delta < 0 {
                // 33-bit wrap; a segment never spans one, but the arithmetic should not go negative.
                delta += 1 << 33
            }
            // A second is a discontinuity, not a frame interval.
            if delta > 0, delta < 90000 {
                deltas.append(delta)
            }
        }
        guard deltas.count >= minimumSteps else { return nil }

        let rough = median(deltas)
        guard rough > 0 else { return nil }
        let kept = deltas.filter { abs(Double($0 - rough)) <= Double(rough) * acceptedSpread }
        guard kept.count >= minimumSteps else { return nil }

        let step = median(kept)
        guard step > 0 else { return nil }
        let framesPerSecond = 90000 / Double(step)
        guard let rate = FrameRateMatching.refreshRate(forNominalFrameRate: Float(framesPerSecond)) else {
            return nil
        }
        return Measurement(rate: rate, steps: kept.count)
    }

    /// Convenience form for callers that only need the rate.
    public static func rate(from data: Data) async -> Float? {
        await measure(from: data)?.rate
    }

    // MARK: - Transport stream

    /// DTS (or PTS when a PES carries no DTS) of every video PES header in the data, in decode order.
    private static func dtsTimestamps(in data: Data) -> [Int64] {
        let bytes = [UInt8](data)
        var timestamps: [Int64] = []
        var index = 0
        while index + 188 <= bytes.count {
            guard bytes[index] == 0x47 else {
                // Not on a packet boundary: step back onto the next sync byte instead of assuming alignment.
                index += 1
                continue
            }
            let second = bytes[index + 1]
            let startsPayload = second & 0x40 != 0
            let control = (bytes[index + 3] >> 4) & 0x3
            var payload = index + 4
            if control & 0x2 != 0 {
                payload += 1 + Int(bytes[index + 4])
            }
            let videoPayloadStarts = startsPayload
                && control & 0x1 != 0
                && Self.isVideoPESStart(bytes, at: payload, packetEnd: index + 188)
            if videoPayloadStarts {
                let flags = bytes[payload + 7]
                let hasPTS = flags & 0x80 != 0
                let hasDTS = flags & 0x40 != 0
                if hasDTS {
                    timestamps.append(timestamp(bytes, at: payload + 14))
                } else if hasPTS {
                    timestamps.append(timestamp(bytes, at: payload + 9))
                }
            }
            index += 188
        }
        return timestamps
    }

    /// Whether the payload at `payload` starts a video PES (`00 00 01` + stream id 0xE0…0xEF).
    private static func isVideoPESStart(_ bytes: [UInt8], at payload: Int, packetEnd: Int) -> Bool {
        guard payload + 19 <= packetEnd else { return false }
        return bytes[payload] == 0x00
            && bytes[payload + 1] == 0x00
            && bytes[payload + 2] == 0x01
            && (0xE0 ... 0xEF).contains(bytes[payload + 3])
    }

    /// 33-bit PTS/DTS at `offset`, in 90 kHz units.
    private static func timestamp(_ bytes: [UInt8], at offset: Int) -> Int64 {
        let first = Int64(bytes[offset] >> 1 & 0x07) << 30
        let second = Int64(bytes[offset + 1]) << 22
        let third = Int64(bytes[offset + 2] >> 1) << 15
        let fourth = Int64(bytes[offset + 3]) << 7
        let fifth = Int64(bytes[offset + 4] >> 1)
        return first | second | third | fourth | fifth
    }

    /// Median; the mean of the two middle values for an even count.
    private static func median(_ values: [Int64]) -> Int64 {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}
