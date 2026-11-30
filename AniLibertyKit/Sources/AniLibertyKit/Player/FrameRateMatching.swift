import Foundation

/// Maps a measured frame rate onto the broadcast rate a television can actually switch to.
///
/// AniLiberty serves H.264 in MPEG-TS and the playlist carries no `FRAME-RATE`, so the player can only measure
/// what the video stream is doing. That measurement drifts — 23.976 arrives as 23.974428, 59.94 as 59.945 —
/// while a television takes only one of its own standard rates. The player therefore asks for the nearest
/// broadcast rate and, when nothing fits confidently, asks for nothing and leaves the screen as it is.
public enum FrameRateMatching {
    /// Broadcast rates a television can be asked to refresh at: film, PAL and NTSC families with their
    /// doubled variants. Order matters only for exact ties, where the lower rate wins.
    private static let broadcastRates: [Float] = [23.976, 24, 25, 29.97, 30, 47.952, 48, 50, 59.94, 60]

    /// Largest relative distance at which a measurement is still trusted: one percent.
    private static let tolerance: Float = 0.01

    /// Broadcast rate closest to a measured frame rate.
    ///
    /// - Parameter frameRate: Frame rate the player measured, in frames per second.
    /// - Returns: The broadcast rate the measurement belongs to, or `nil` when the value is unusable (zero,
    ///   negative, NaN, infinite) or further than one percent from every known rate. The app must change
    ///   nothing on a `nil`.
    public static func refreshRate(forNominalFrameRate frameRate: Float) -> Float? {
        guard frameRate > 0, frameRate.isFinite else { return nil }

        // Relative distance, not absolute: one frame per second is a big miss at 24 and a rounding error at 60.
        let nearest = broadcastRates.min { lhs, rhs in
            abs(frameRate - lhs) / lhs < abs(frameRate - rhs) / rhs
        }
        guard let nearest, abs(frameRate - nearest) / nearest <= tolerance else { return nil }
        return nearest
    }
}
