import Foundation

/// What one playback session remembers about frame rates, and whether the video pipeline may be touched.
///
/// Measuring a rate means attaching an `AVPlayerItemVideoOutput` to the item that is playing. On the owner's
/// Apple TV that tap, landing next to an episode change, rebooted the box (ADR 0059), so it is rationed now:
///
/// - a stream whose rate was already measured in this session is not measured again — episodes of one release
///   at one quality share their rate, so a typical episode change never opens a tap at all;
/// - a tap is only ever reserved while the viewer's switch is on and the item it would go on is the item in the
///   player.
///
/// The type holds no AVFoundation objects and never touches a player: it is the bookkeeping that decides, and
/// it can be driven from tests.
public struct FrameRateSession: Sendable {
    /// Creates an empty session: nothing measured, no tap reserved.
    public init() {}

    /// What identifies a stream for frame-rate purposes: the release and the quality, never the episode.
    ///
    /// AniLiberty serves `…/videos/media/ts/{release}/{episode}/{quality}/{hash}.m3u8`, so two episodes of one
    /// release at one quality share a rate, while another quality is another encode and another rate. A URL
    /// without that shape keeps its whole path: an unknown stream is never assumed to match another one.
    public struct StreamKey: Hashable, Sendable, CustomStringConvertible {
        /// Release and quality, or the stream's own path when it does not carry them.
        public let value: String

        /// Derives the key from a playlist URL.
        ///
        /// - Parameter url: The playlist the item plays.
        public init(url: URL) {
            let components = url.pathComponents
            let host = url.host ?? ""
            if let ts = components.lastIndex(of: "ts"), components.count > ts + 3 {
                value = "\(host)/\(components[ts + 1])/\(components[ts + 3])"
            } else {
                value = "\(host)\(url.path)"
            }
        }

        /// Release and quality, for logs.
        public var description: String {
            value
        }
    }

    /// Rates measured in this session, by stream.
    private var rates: [StreamKey: Float] = [:]

    /// Whether a tap is reserved right now.
    private var tapIsReserved = false

    /// Whether a tap is reserved right now.
    public var isFrameTapReserved: Bool {
        tapIsReserved
    }

    /// The rate this session already measured for the stream at `url`.
    ///
    /// - Parameter url: Playlist of the item in the player.
    /// - Returns: The measured rate, or `nil` when this stream has not been measured yet.
    public func measuredRate(forStreamAt url: URL) -> Float? {
        rates[StreamKey(url: url)]
    }

    /// Records a measured rate for the stream at `url`.
    ///
    /// - Parameters:
    ///   - rate: Frames per second measured from the video; zero and below are not a rate.
    ///   - url: Playlist of the item it was measured on.
    public mutating func remember(_ rate: Float, forStreamAt url: URL) {
        guard rate > 0, rate.isFinite else { return }
        rates[StreamKey(url: url)] = rate
    }

    /// Whether a tap may be attached now; marks it as reserved when it may.
    ///
    /// Everything that makes a tap unsafe is refused here, so no caller repeats the rules: the viewer's switch
    /// must be on, the item must be the one in the player, and only one tap may exist at a time.
    ///
    /// - Parameters:
    ///   - matchesDisplayFrameRate: The viewer's «Согласовывать частоту кадров» switch.
    ///   - itemIsCurrent: Whether the item the tap would go on is `player.currentItem`.
    /// - Returns: `true` when the caller may attach the tap; it must call ``releaseFrameTap()`` afterwards.
    public mutating func reserveFrameTap(matchesDisplayFrameRate: Bool, itemIsCurrent: Bool) -> Bool {
        guard matchesDisplayFrameRate, itemIsCurrent, !tapIsReserved else { return false }
        tapIsReserved = true
        return true
    }

    /// Gives the tap back. Called after every tap, whatever it measured.
    public mutating func releaseFrameTap() {
        tapIsReserved = false
    }
}
