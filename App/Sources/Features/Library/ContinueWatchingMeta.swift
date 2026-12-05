import AniLibertyKit
import Foundation

/// What «Продолжить просмотр» knows about one record besides its release: how far the episode got, and which
/// episode it was.
///
/// One value travels from ``ContinueWatchingViewModel`` to the card and to the caption panel under the rail, so
/// the bar's width, the number in the panel and the card's accessibility value are all the same integer — the
/// percentage is computed once, when the record is read, and never re-rounded somewhere else.
struct ContinueWatchingMeta: Equatable, Sendable {
    /// Watched part of the episode, as a whole percent in `0...100`.
    let percent: Int
    /// One-based episode number, or `nil` when the record has none or names an episode the release no longer
    /// publishes.
    let episodeOrdinal: Int?
    /// Whether the episode was watched to the end, which turns the bar full and the caption into «просмотрено».
    let isFinished: Bool
}

extension Release {
    /// The highest episode number the release publishes, or `nil` when it does not say.
    ///
    /// The detail endpoint the library resolves by alias ships the episode list, and its highest `ordinal` is
    /// what "the release has N episodes" means to a viewer. A release that ships no list falls back to the
    /// announced `episodesTotal`; a release that says nothing at all answers `nil`, and the panel then trusts
    /// the stored number rather than hiding it.
    var lastPublishedEpisodeOrdinal: Int? {
        if let highest = episodes.map(\.ordinal).max() {
            return highest
        }
        return episodesTotal
    }

    /// The stored episode number, kept only while the release still publishes that episode.
    ///
    /// A position can outlive its episode: the service removes a season, the record stays. «Серия 7» under a
    /// release that publishes five of them is exactly the report this answers, so the number is dropped and the
    /// panel keeps the percentage alone.
    ///
    /// - Parameter ordinal: Episode number stored with the position, or `nil`.
    /// - Returns: The same number when it is still real, `nil` otherwise.
    func publishedOrdinal(_ ordinal: Int?) -> Int? {
        guard let ordinal else {
            return nil
        }
        guard !episodes.isEmpty || episodesTotal != nil else {
            return ordinal
        }
        if !episodes.isEmpty {
            return episodes.contains { $0.ordinal == ordinal } ? ordinal : nil
        }
        guard let announced = episodesTotal else {
            return ordinal
        }
        return ordinal <= announced ? ordinal : nil
    }
}
