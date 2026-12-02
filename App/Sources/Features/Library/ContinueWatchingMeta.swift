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
    /// One-based episode number, or `nil` for a record written before the field existed.
    let episodeOrdinal: Int?
}
