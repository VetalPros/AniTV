import AniLibertyKit
import SwiftUI

/// Every focusable control of the detail screen's hero block.
///
/// The screen opens on `.resume`/`.play` (ADR 0012) — the heart, the collection button and the ten
/// rating stars are only ever reached with the remote, never by the default focus.
enum DetailHeroAction: Hashable {
    case resume
    case play
    case favorite
    case collection
    /// One of the ten stars, carrying its `1...10` position so each star is its own focus stop.
    case ratingStar(Int)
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
    ///
    /// Six labels fit the column at 22 pt, but a long localisation or a seventh flag must not be
    /// clipped: the row wraps instead of truncating, with the same 14 pt step on both axes.
    private var chips: some View {
        WrapLayout(horizontalSpacing: 14, verticalSpacing: 14) {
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
                    // Dimmed but above the synopsis: `.secondary` drops it too far on the backdrop.
                    .foregroundStyle(Color.white.opacity(0.72))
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
                .font(DesignTokens.Typography.detailBody)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.metaSummary")
        }
    }

    @ViewBuilder
    private var genreLine: some View {
        let line = model.genreLine
        if !line.isEmpty {
            Text(verbatim: line)
                .font(DesignTokens.Typography.detailCallout)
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
                .foregroundStyle(
                    GlassGlyph.tint(active: model.account.isFavorite, isFocused: focus.wrappedValue == .favorite)
                )
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .favorite)
        .accessibilityIdentifier("detail.favoriteButton")
        .accessibilityLabel(model.account.isFavorite ? Text("detail.favorite.remove") : Text("detail.favorite.add"))
    }

    /// The collection entry: the native tvOS menu of statuses, with the current one marked inside it.
    ///
    /// Signed out there is no menu at all: Select drops the pairing invitation under the button and
    /// nothing is sent. The menu is a SwiftUI `Menu`, which on tvOS is the system popup that opens on
    /// Select — the same `UIMenu` surface as `.contextMenu`, without the long hold that the remote of
    /// a UI test cannot produce. `.contextMenu` was tried and rejected for that reason: its long press
    /// is not synthesizable on tvOS (`pressForDuration:` is unavailable there), so the primary path
    /// could not be tested at all.
    @ViewBuilder
    private var collectionButton: some View {
        if model.account.canEditCollection {
            collectionMenu
        } else {
            collectionButtonBody
        }
    }

    private var collectionMenu: some View {
        Menu {
            ForEach(CollectionType.allCases, id: \.rawValue) { type in
                Button {
                    applyCollection(type)
                } label: {
                    collectionMenuLabel(for: type)
                }
                .accessibilityIdentifier("collectionMenu.option.\(type.rawValue)")
            }
            if model.account.collection != nil {
                Button(role: .destructive) {
                    applyCollection(nil)
                } label: {
                    Label("detail.collection.remove", systemImage: "trash")
                }
                .accessibilityIdentifier("collectionMenu.remove")
            }
        } label: {
            collectionButtonLabel
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .collection)
        .accessibilityIdentifier("detail.collectionButton")
        // The visible title is the status, but the label stays the action: VoiceOver reads the action
        // followed by the value, and the button's own title cannot be mistaken for a menu row.
        .accessibilityLabel(Text("detail.collection.open"))
        .accessibilityValue(collectionValue)
        .accessibilityHint(Text("detail.collection.hint"))
    }

    /// One menu row; the collection the release is already in carries the system checkmark.
    @ViewBuilder
    private func collectionMenuLabel(for type: CollectionType) -> some View {
        if model.account.collection == type {
            Label(type.titleKey, systemImage: "checkmark")
                .accessibilityValue(Text("detail.collection.selected"))
        } else {
            Text(type.titleKey)
        }
    }

    /// The entry mirrors the heart: filled and accent-tinted with the status name once the release is
    /// in a collection, outlined and «В коллекцию» otherwise. The text sets no colour of its own, so
    /// `.glass` can invert it in focus: an explicit `foregroundStyle` wins over that inversion.
    private var collectionButtonLabel: some View {
        let collection = model.account.collection
        let title: LocalizedStringKey = collection?.titleKey ?? "detail.collection.open"
        return Label {
            Text(title)
                .accessibilityLabel(Text("detail.collection.open"))
        } icon: {
            Image(systemName: collection == nil ? "bookmark" : "bookmark.fill")
                .foregroundStyle(
                    GlassGlyph.tint(active: collection != nil, isFocused: focus.wrappedValue == .collection)
                )
                .accessibilityHidden(true)
        }
        // The same size as «Смотреть» and «Продолжить»: the row is one line of actions, not a hierarchy.
        .font(.system(size: 22, weight: .medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    /// Signed out: the button exists only to explain how to pair this TV.
    private var collectionButtonBody: some View {
        Button {
            _ = model.account.requestCollectionEditing()
        } label: {
            collectionButtonLabel
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .collection)
        .accessibilityIdentifier("detail.collectionButton")
        .accessibilityLabel(Text("detail.collection.open"))
        .accessibilityValue(collectionValue)
    }

    /// Applies one menu choice; the menu closes itself and a failure shows under the button.
    private func applyCollection(_ type: CollectionType?) {
        Task { _ = await model.account.setCollection(type) }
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
                .font(DesignTokens.Typography.detailRatingLabel)
                .foregroundStyle(.secondary)
            Text(verbatim: rating.formatted(.number.precision(.fractionLength(1))))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if let votes {
                Text(verbatim: votes.formatted())
                    .font(DesignTokens.Typography.detailRatingLabel)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel(Text("detail.rating.votes.count \(votes)"))
                    .accessibilityIdentifier("detail.ratingVotes")
            }
        }
        .frame(minWidth: 190, alignment: .leading)
    }

    // MARK: Own score

    /// The viewer's score: ten focusable stars with the caption on their right.
    ///
    /// It is the last focusable block of the column, so Down leaves the hero for the synopsis.
    private var ratingBlock: some View {
        RatingStarsView(account: model.account, focus: focus)
    }
}
