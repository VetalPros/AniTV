import AniLibertyKit
import Foundation

/// Everything the player screen needs, resolved once on the detail screen.
///
/// Resolving the stream URL before presenting the player keeps `AVPlayer` setup synchronous and
/// makes the "release is not playable" case a disabled button instead of a runtime failure.
///
/// The request also carries the release's playable episode list. The player needs it to move between
/// episodes without leaving the screen: the transport-bar controls and autoplay both ask "what follows
/// this one", and after one switch the answer is no longer the neighbour the detail screen handed over.
struct PlaybackRequest: Identifiable {
    let id: UUID
    /// Alias of the release, used as the key of the persisted playback progress.
    let releaseAlias: String
    let releaseTitle: String
    let episodeTitle: String
    let episode: Episode
    let source: PlaybackSource
    /// Position to start at, or `nil` to play the episode from the beginning.
    let startAt: TimeInterval?
    /// Every playable episode of the release, in broadcast order.
    let episodes: [Episode]
    /// Release facts for the system's «Сведения» panel and its staff tab, `nil` for a host that has none.
    var info: PlaybackInfo?

    /// The list, ready to answer "what comes before and after this episode".
    private var sequence: EpisodeSequence {
        EpisodeSequence(episodes: episodes)
    }

    /// Episode before this one, when there is one.
    var previousEpisode: Episode? {
        sequence.previous(before: episode.id)
    }

    /// The next playable episode of the release, when there is one.
    ///
    /// The player offers it at the end of the episode and, while the ending is showing, only when the
    /// credits run into the end of the file, so post-credit inserts are never skipped.
    var nextEpisode: Episode? {
        sequence.next(after: episode.id)
    }

    /// A request for another episode of the same release, starting from its beginning.
    ///
    /// - Parameters:
    ///   - episode: Episode to switch to.
    ///   - startAt: Position to start at, or `nil` for the beginning.
    /// - Returns: The request, or `nil` when the episode has no usable stream.
    func request(for episode: Episode, startAt: TimeInterval? = nil) -> PlaybackRequest? {
        guard let source = StreamResolver.preferredSource(for: episode) else { return nil }
        return PlaybackRequest(
            id: episode.id,
            releaseAlias: releaseAlias,
            releaseTitle: releaseTitle,
            episodeTitle: episode.displayTitle,
            episode: episode,
            source: source,
            startAt: startAt,
            episodes: episodes,
            info: info
        )
    }
}
