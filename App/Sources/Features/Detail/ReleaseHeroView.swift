import AniLibertyKit
import SwiftUI

/// Every focusable control of the detail screen's hero block.
///
/// The screen opens on `.resume`/`.play` (ADR 0012) — the heart, the collection button and the rating
/// slider are only ever reached with the remote, never by the default focus.
enum DetailHeroAction: Hashable {
    case resume
    case play
    case favorite
    case collection
    case ratingSlider
    case synopsisToggle
}

/// Hero block of the release detail screen, composed like the site: a large poster beside one column
/// with the chips, titles, summary line, genres, actions, ratings and the viewer's score.
///
/// It is a focus section of its own, so Down/Up move between blocks instead of hunting for a neighbour.
struct ReleaseHeroView: View {
    let release: Release
    let model: ReleaseDetailViewModel
    var focus: FocusState<DetailHeroAction?>.Binding
    let onResume: () -> Void
    let onPlay: () -> Void
    let onFavorite: () -> Void
    let onCollection: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 52) {
            RemoteImage(url: model.posterURL)
                // `RemoteImage` fills whatever frame it is given, so both dimensions have to come from
                // the 2:3 poster ratio — a width-only frame leaves the height unbounded and slices the
                // artwork.
                .frame(
                    width: DesignTokens.heroPosterWidth,
                    height: DesignTokens.heroPosterWidth / DesignTokens.posterAspectRatio
                )
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.6), radius: 30, y: 16)

            VStack(alignment: .leading, spacing: 16) {
                chips
                titles
                summaryLine
                genreLine
                blockingNotice
                actionRow
                ratingsRow
                ratingBlock
            }
            .frame(maxWidth: 1300, alignment: .leading)
        }
        // Sections make the vertical chain predictable: the engine moves between blocks, so Down from
        // the hero lands on the synopsis control instead of jumping over it into the grid.
        .focusSection()
    }

    // MARK: Chips

    /// Status and catalogue flags, above the title and in the order the site uses.
    private var chips: some View {
        HStack(spacing: 10) {
            if release.isOngoing == true {
                GlassBadge(title: "badge.ongoing", tint: Palette.accent.opacity(0.9))
            }
            if let ageRating = release.ageRating {
                GlassBadge(title: LocalizedStringKey(ageRating))
            }
            if let type = release.type?.description ?? release.type?.value {
                GlassBadge(title: LocalizedStringKey(type))
            }
            if let year = release.year {
                GlassBadge(title: LocalizedStringKey(String(year)))
            }
            if let season = release.season?.description ?? release.season?.value {
                GlassBadge(title: LocalizedStringKey(season))
            }
            if let day = publishDayLabel {
                GlassBadge(title: LocalizedStringKey(day))
            }
        }
    }

    /// Broadcast day, preferring the localised weekday over the service's Russian label.
    private var publishDayLabel: String? {
        guard let publishDay = release.publishDay else { return nil }
        if let value = publishDay.value, (1 ... 7).contains(value) {
            return String(localized: String.LocalizationValue("weekday.\(value)"))
        }
        return publishDay.description
    }

    // MARK: Titles

    private var titles: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: release.title)
                .font(DesignTokens.Typography.detailTitle)
                .foregroundStyle(.white)
                .lineLimit(2)
            if let originalTitle = release.originalTitle {
                Text(verbatim: originalTitle)
                    .font(DesignTokens.Typography.detailOriginalTitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    /// Episodes watched, time spent and average episode length — only the parts with data behind them.
    @ViewBuilder
    private var summaryLine: some View {
        let parts = model.metaSummaryParts
        if !parts.isEmpty {
            Text(verbatim: parts.joined(separator: " · "))
                .font(DesignTokens.Typography.body)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.metaSummary")
        }
    }

    @ViewBuilder
    private var genreLine: some View {
        let line = model.genreLine
        if !line.isEmpty {
            Text(verbatim: line)
                .font(DesignTokens.Typography.callout)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .accessibilityIdentifier("detail.genres")
        }
    }

    @ViewBuilder
    private var blockingNotice: some View {
        if release.isBlockedByGeo {
            noticeRow(systemImage: "globe", text: "detail.blocked.geo", tint: Palette.accent)
        } else if release.isBlockedByCopyrights {
            noticeRow(systemImage: "lock", text: "detail.blocked.copyrights", tint: Palette.accent)
        }
    }

    private func noticeRow(systemImage: String, text: LocalizedStringKey, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(text)
                .font(DesignTokens.Typography.callout)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    /// Primary and secondary actions share one row: «Продолжить», «Смотреть», the favourite heart and
    /// «В коллекцию», in that order, so Left/Right walk them left to right. The score block follows
    /// the aggregates below.
    private var actionRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                if model.resumeRequest != nil {
                    resumeButton
                }
                playButton
                favoriteButton
                collectionButton
            }
            favoriteFeedback
            if let message = model.account.collectionMessage {
                DetailAccountMessageView(message: message, identifier: "detail.collectionMessage")
            }
        }
    }

    /// The action the row offers first: continuing when there is progress, otherwise the primary play.
    private var primaryAction: DetailHeroAction {
        model.resumeRequest != nil ? .resume : .play
    }

    private var resumeButton: some View {
        Button(action: onResume) {
            Label("detail.resume", systemImage: "play.circle")
                .font(.system(size: 22, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .resume)
        .accessibilityIdentifier("detail.resumeButton")
    }

    private var playButton: some View {
        Button(action: onPlay) {
            Label("detail.watch", systemImage: "play.fill")
                .font(.system(size: 22, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
        }
        .buttonStyle(.glassProminent)
        .disabled(!model.isPlayable)
        .opacity(model.isPlayable ? 1 : 0.5)
        .accessibilityHint(Text(model.playableEpisode?.displayTitle ?? ""))
        .focused(focus, equals: .play)
        .accessibilityIdentifier("detail.playButton")
    }

    private var favoriteButton: some View {
        Button(action: onFavorite) {
            Image(systemName: model.account.isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(model.account.isFavorite ? Palette.accent : Color.white)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .favorite)
        .accessibilityIdentifier("detail.favoriteButton")
        .accessibilityLabel(model.account.isFavorite ? Text("detail.favorite.remove") : Text("detail.favorite.add"))
    }

    private var collectionButton: some View {
        Button(action: onCollection) {
            Label("detail.collection.open", systemImage: "bookmark")
                .font(.system(size: 20, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .collection)
        // The bar sits under the aggregates, where a directional walk cannot reach it from here.
        // Right is bridged explicitly, and on the next turn so the same press cannot also land on
        // the newly focused bar and change the score. The chain still reads
        // «Смотреть» → heart → «В коллекцию» → the bar.
        .onMoveCommand { direction in
            guard direction == .right else { return }
            Task { @MainActor in
                focus.wrappedValue = .ratingSlider
            }
        }
        .accessibilityIdentifier("detail.collectionButton")
        .accessibilityValue(collectionValue)
    }

    /// Current collection as the button's accessibility value, empty when it is in none.
    private var collectionValue: Text {
        if let collection = model.account.collection {
            return Text(collection.titleKey)
        }
        return Text(verbatim: "")
    }

    /// One line under the actions: how to pair this TV, or why the favourite was not saved.
    @ViewBuilder
    private var favoriteFeedback: some View {
        if let message = model.account.favoriteMessage {
            DetailAccountMessageView(message: message, identifier: "detail.favoriteMessage")
        }
    }

    // MARK: Ratings

    private var hasRatings: Bool {
        release.averageRating != nil || release.shikimori?.rating != nil || release.mal?.rating != nil
    }

    /// Our own aggregate, Shikimori and MAL side by side; a missing source is simply not drawn.
    @ViewBuilder
    private var ratingsRow: some View {
        if hasRatings {
            HStack(alignment: .top, spacing: 56) {
                if let rating = release.averageRating {
                    ratingColumn("detail.rating.ours", rating: rating, votes: release.ratingVotes)
                }
                if let rating = release.shikimori?.rating {
                    ratingColumn("detail.rating.shikimori", rating: rating, votes: release.shikimori?.votes)
                }
                if let rating = release.mal?.rating {
                    ratingColumn("detail.rating.mal", rating: rating, votes: release.mal?.votes)
                }
            }
            .accessibilityIdentifier("detail.ratings")
        }
    }

    private func ratingColumn(_ title: LocalizedStringKey, rating: Double, votes: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DesignTokens.Typography.callout)
                .foregroundStyle(.secondary)
            Text(verbatim: rating.formatted(.number.precision(.fractionLength(1))))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if let votes {
                Text(verbatim: votes.formatted())
                    .font(DesignTokens.Typography.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel(Text("detail.rating.votes.count \(votes)"))
                    .accessibilityIdentifier("detail.ratingVotes")
            }
        }
        .frame(minWidth: 190, alignment: .leading)
    }

    // MARK: Own score

    /// The viewer's score: a focusable bar with ten read-only stars underneath.
    ///
    /// SwiftUI's `Slider` and UIKit's `UISlider` are unavailable on tvOS, so ``RatingSlider`` draws the
    /// system interaction itself. It is the last focusable control of the column, so Left/Right walk
    /// into it after the collection button and Down leaves the hero for the synopsis.
    private var ratingBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ratingTitle)
                .font(DesignTokens.Typography.callout)
                .foregroundStyle(.secondary)
            RatingSlider(
                value: model.account.ratingScore,
                isEnabled: model.account.canRate,
                focus: focus,
                upTarget: primaryAction,
                onStep: model.account.changeRating(by:)
            )
            stars
            if let message = model.account.ratingMessage {
                DetailAccountMessageView(message: message, identifier: "detail.ratingMessage")
            }
        }
    }

    private var ratingTitle: LocalizedStringKey {
        model.account.ratingScore == 0
            ? "detail.rating.empty"
            : "detail.rating.value \(model.account.ratingScore)"
    }

    /// Ten stars as an indicator: not buttons, not focusable, announced as one value.
    private var stars: some View {
        HStack(spacing: 5) {
            ForEach(1 ... 10, id: \.self) { score in
                Image(systemName: score <= model.account.ratingScore ? "star.fill" : "star")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(
                        score <= model.account.ratingScore ? Palette.accent : Color.white.opacity(0.22)
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("detail.rating.title"))
        .accessibilityValue(Text(verbatim: String(model.account.ratingScore)))
        .accessibilityIdentifier("detail.ratingStars")
    }
}
