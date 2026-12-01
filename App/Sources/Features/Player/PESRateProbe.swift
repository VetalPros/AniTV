import AniLibertyKit
import Foundation
import os

/// Reads the frame rate of a stream from the first PES timestamps of its first segment.
///
/// The tap of ADR 0059 is gone (it escalated a PMGR fault on the owner's Apple TV) and SPS carries no VUI
/// timing, so the rate comes from the transport stream itself: PES DTS values are 90 kHz apart by exactly one
/// frame duration. This type is the only network side of that: one request per `host + release + quality`,
/// read as a byte stream and abandoned as soon as ten frame intervals are in hand or 300 KB were read.
///
/// The segment URL is derived from the playlist URL, which AniLiberty serves as
/// `…/{hash}.m3u8` with `…/{hash}_00000.ts` next to it. Deriving it avoids a second request for the playlist;
/// a stream that does not follow that shape produces no rate and the screen is left alone.
///
/// Results live in memory, so changing an episode at the same quality asks for nothing at all.
@MainActor
final class PESRateProbe {
    static let shared = PESRateProbe()

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// The media segment is read only this far: ten to twenty PES headers are inside the first ~300 KB.
    private static let maximumBytes = 300_000

    /// A hard wall for the whole request: the picture is already playing while this runs.
    private static let budget = Duration.seconds(5)

    /// Stop early once this many frame intervals are in hand.
    private static let enoughSteps = 10

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 5
        configuration.httpAdditionalHeaders = [
            "User-Agent": AniLibertyConfiguration.default.userAgent,
        ]
        return URLSession(configuration: configuration)
    }()

    /// Measured rates by `host/release/quality`.
    private var cache: [String: PESFrameRate.Measurement] = [:]

    private init() {}

    /// The rate for `playlist`, fetching the first segment when this key has not been measured yet.
    ///
    /// - Parameter playlist: The `.m3u8` URL the player holds.
    /// - Returns: A normalised rate with its step count, or `nil` when the bytes carry no usable timing.
    func measurement(for playlist: URL) async -> PESFrameRate.Measurement? {
        let key = Self.key(for: playlist)
        let label = Self.label(for: playlist)
        if let cached = cache[key] {
            Self.logger.info(
                "PES rate \(cached.rate, privacy: .public) from \(cached.steps, privacy: .public) steps (\(label, privacy: .public), cache)"
            )
            return cached
        }
        guard let segment = Self.firstSegment(for: playlist) else { return nil }

        let started = ContinuousClock.now
        let deadline = started.advanced(by: Self.budget)
        var request = URLRequest(url: segment)
        request.timeoutInterval = 5
        var data = Data()
        data.reserveCapacity(Self.maximumBytes)
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200 ..< 300).contains(status) else {
                Self.logger.info("PES probe: segment answered \(status, privacy: .public)")
                return nil
            }
            var sinceCheck = 0
            for try await byte in bytes {
                data.append(byte)
                sinceCheck += 1
                if data.count >= Self.maximumBytes {
                    break
                }
                if sinceCheck >= 65536 {
                    sinceCheck = 0
                    if Task.isCancelled {
                        return nil
                    }
                    let measurement = await PESFrameRate.measure(from: data)
                    if let measurement, measurement.steps >= Self.enoughSteps {
                        return store(measurement, key: key, label: label, started: started)
                    }
                    if ContinuousClock.now >= deadline {
                        break
                    }
                }
            }
        } catch {
            Self.logger.info("PES probe failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        guard let measurement = await PESFrameRate.measure(from: data) else { return nil }
        return store(measurement, key: key, label: label, started: started)
    }

    // MARK: - Helpers

    private func store(
        _ measurement: PESFrameRate.Measurement,
        key: String,
        label: String,
        started: ContinuousClock.Instant
    ) -> PESFrameRate.Measurement {
        cache[key] = measurement
        let elapsed = ContinuousClock.now - started
        let milliseconds = Int(elapsed.components.seconds * 1000)
            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        Self.logger.info(
            """
            pes rate=\(measurement.rate, privacy: .public) steps=\(measurement.steps, privacy: .public) \
            took=\(milliseconds, privacy: .public) ms from \(label, privacy: .public)
            """
        )
        return measurement
    }

    /// `host/release/quality`, which is what a playback session shares between episodes.
    private static func key(for playlist: URL) -> String {
        let components = playlist.pathComponents
        if let ts = components.lastIndex(of: "ts"), components.count > ts + 3 {
            return "\(playlist.host ?? "")/\(components[ts + 1])/\(components[ts + 3])"
        }
        return "\(playlist.host ?? "")\(playlist.path)"
    }

    /// `…/{hash}.m3u8` → `…/{hash}_00000.ts`, without the playlist's query.
    private static func firstSegment(for playlist: URL) -> URL? {
        guard playlist.path.hasSuffix(".m3u8") else { return nil }
        var components = URLComponents(url: playlist, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        components?.path = String(playlist.path.dropLast(5)) + "_00000.ts"
        return components?.url
    }

    /// `host/qualityp`, never a token or a path.
    private static func label(for playlist: URL) -> String {
        let components = playlist.pathComponents
        if let ts = components.lastIndex(of: "ts"), components.count > ts + 3 {
            return "\(playlist.host ?? "?")/\(components[ts + 3])p"
        }
        return playlist.host ?? "?"
    }
}
