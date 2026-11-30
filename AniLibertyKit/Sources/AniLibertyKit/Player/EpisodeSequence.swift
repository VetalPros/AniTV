import Foundation

/// The ordered episodes of a release and the neighbours of whichever one is being watched.
///
/// The player used to know only the episode in front of it, so moving to another one meant closing the
/// screen and letting the detail view present a new player. Both the transport-bar controls and autoplay
/// need the whole list: after one switch, "next" is no longer the neighbour the detail screen handed over.
///
/// The sequence is a value: the app builds it from the release payload and rebuilds the playback request
/// from it, so the neighbour rule lives in one place and is unit-tested without a simulator.
public struct EpisodeSequence: Sendable, Equatable {
    /// Episodes in broadcast order. Callers pass only episodes that can actually be played, otherwise the
    /// transport bar would offer a neighbour it cannot start.
    public let episodes: [Episode]

    /// Creates a sequence.
    ///
    /// - Parameter episodes: Episodes in broadcast order, playable ones only.
    public init(episodes: [Episode]) {
        self.episodes = episodes
    }

    /// Position of `episodeID` in the sequence.
    ///
    /// - Parameter episodeID: Identifier of the episode being watched.
    /// - Returns: Zero-based index, or `nil` when the episode is not in this release.
    public func index(of episodeID: UUID) -> Int? {
        episodes.firstIndex { $0.id == episodeID }
    }

    /// Episode immediately before `episodeID`.
    ///
    /// - Parameter episodeID: Identifier of the episode being watched.
    /// - Returns: The previous episode, or `nil` for the first one and for an unknown id.
    public func previous(before episodeID: UUID) -> Episode? {
        guard let index = index(of: episodeID), index > 0 else { return nil }
        return episodes[index - 1]
    }

    /// Episode immediately after `episodeID`.
    ///
    /// - Parameter episodeID: Identifier of the episode being watched.
    /// - Returns: The next episode, or `nil` for the last one and for an unknown id.
    public func next(after episodeID: UUID) -> Episode? {
        guard let index = index(of: episodeID), index + 1 < episodes.count else { return nil }
        return episodes[index + 1]
    }
}
