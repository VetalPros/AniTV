import AniLibertyKit
import SwiftUI

/// Grid of episode cards with a configurable column count: three columns on the old detail layout, one
/// column in the episode panel behind «Смотреть».
///
/// Built with the eager `Grid` on purpose: `LazyVGrid` only instantiates the cells that intersect the
/// visible area, so a card outside the visible part of the scroll view would not exist at all — nothing
/// would be focusable and focus could never scroll the list to it. A release holds a handful of rows, so
/// building them eagerly costs nothing.
struct EpisodeGrid: View {
    let episodes: [Episode]
    /// Accessibility identifier every card carries, so each screen can be queried on its own.
    let identifier: String
    /// Columns of the grid. The panel draws one, so a card keeps its three-column width there.
    var columns = 3
    /// Focus owner when the enclosing screen decides which card starts focused, as the panel does.
    var focus: FocusState<UUID?>.Binding?
    let playableQuality: (Episode) -> StreamQuality?
    /// Watched fraction of an episode, `nil` when it was never played.
    var progressFraction: (UUID) -> Double? = { _ in nil }
    /// Whether an episode carries a watched mark; its bar is full even when the length is unknown.
    var isFinished: (UUID) -> Bool = { _ in false }
    /// Episode «Продолжить» would open, when there is one.
    var currentEpisodeID: UUID?
    /// Whether ▶❚❚ marks the episode; off when the settings switch is off.
    var canMark = false
    /// Called with the new watched state when ▶❚❚ is pressed on a focused card.
    var onToggleFinished: ((Episode, Bool) -> Void)?
    let onSelect: (Episode) -> Void

    /// Gap between the rows. 26 pt keeps three full cards and half of the fourth on the panel's height while
    /// giving the title and «N эпизод» of one card air from the next.
    private static let spacing: CGFloat = 26

    var body: some View {
        let rowCount = (episodes.count + columns - 1) / columns
        Grid(alignment: .leading, horizontalSpacing: Self.spacing, verticalSpacing: Self.spacing) {
            ForEach(0 ..< rowCount, id: \.self) { row in
                GridRow(alignment: .top) {
                    ForEach(columnRange(of: row), id: \.self) { index in
                        let episode = episodes[index]
                        EpisodeCard(
                            episode: episode,
                            playableQuality: playableQuality(episode),
                            identifier: identifier,
                            progressFraction: progressFraction(episode.id),
                            isFinished: isFinished(episode.id),
                            isCurrent: episode.id == currentEpisodeID,
                            focus: focus,
                            canMark: canMark,
                            onToggleFinished: onToggleFinished.map { toggle in
                                { marked in toggle(episode, marked) }
                            }
                        ) {
                            onSelect(episode)
                        }
                    }
                }
            }
        }
    }

    private func columnRange(of row: Int) -> Range<Int> {
        let start = row * columns
        return start ..< min(start + columns, episodes.count)
    }
}
