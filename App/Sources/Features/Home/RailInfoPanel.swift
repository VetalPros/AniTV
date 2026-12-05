import AniLibertyKit
import os
import SwiftUI

/// The single caption block under a «Главная» rail: one title line and one metadata line for the card the rail's
/// focus is on (the first card until the rail is ever focused).
///
/// Rails used to repeat the same caption under every poster. That cost a title and a rating line per card and
/// made a rail of posters read as a wall of text; the owner asked for the AndroidTV shape instead — captionless
/// posters with one panel below the rail that follows focus.
///
/// The panel is deliberately inert: it is not focusable, it lets hits through (the remote must never stop here)
/// and it is `accessibilityHidden`, because every card already carries the same title and subtitle in its own
/// accessibility label and VoiceOver would otherwise read the rail twice. Under a UI-test launch argument a
/// hidden ``HomeProbe`` element carries the same text for the tests, outside the hidden subtree.
///
/// The «Серии» piece needs the release detail, because neither the feed nor the catalogue returns episodes.
/// ``EpisodeRangeStore`` is warmed by the rail around the visible window and asked once per release; a range
/// already cached (or already on the wire) is shown in the same pass as the title, and only an uncached card
/// waits out the short dwell before spending a request. If the answer is missing the piece is simply absent.
struct RailInfoPanel: View {
    /// Card the rail's focus is on, or `nil` while the rail has no cards.
    let release: Release?
    /// Session cache of the episode ranges; shared by all three rails.
    let episodeRanges: EpisodeRangeStore
    /// Accessibility identifier of the hidden text probe, or `nil` for no probe.
    var probeIdentifier: String?
    /// Watched progress of `release` when the rail is «Продолжить просмотр», `nil` on every other rail.
    ///
    /// It adds one leading piece — «Серия 3 · 63 %» — and changes nothing else: a rail that passes no value
    /// draws exactly the metadata line it drew before.
    var history: ContinueWatchingMeta?

    /// Published episodes of `release`, once the store has answered.
    @State private var episodes: ClosedRange<Int>?
    /// Release the range in `episodes` belongs to. A focus change that lands while a request is still running
    /// must never paint the previous title's range under the new title.
    @State private var episodesReleaseID: Int?

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "RailInfoPanel")

    /// How long a card has to hold focus before its detail is worth a request. Short enough to feel immediate
    /// when the viewer stops on a poster, long enough that walking a rail does not request every card it passes.
    private static let dwell = Duration.milliseconds(400)
    /// The panel is the only caption a rail has, so it reads at heading size rather than at the size the
    /// per-card captions used: 40 pt for the title, 30 pt for the metadata, which is bigger than the rail's own
    /// 29 pt header on purpose — the eye should land on the release, not on the section name.
    static let titleFont = Font.system(size: 40, weight: .semibold)
    /// Clearance between the rail and the panel, shared with the trailing tile's caption so both sit in the
    /// same place.
    static let topPadding: CGFloat = 26
    /// Metadata line font, shared with the trailing tile's caption so both panels have the same height.
    static let metaFont = Font.system(size: 30, weight: .regular)
    private static let starSize: CGFloat = 26

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                // Every card repeats these two lines in its own label; reading them again here would make
                // VoiceOver walk the rail twice.
                .accessibilityHidden(true)
            probe
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.screenInset)
        // The focused poster grows by about 7.7 % and its lift overhangs the rail's bottom edge; the panel
        // starts below that overhang so a card can never cover its own caption.
        .padding(.top, Self.topPadding)
        // The remote must never stop on the caption: the panel follows focus, it does not take it.
        .allowsHitTesting(false)
        // A new card cancels the wait of the previous one, so passing over a poster never spends its request.
        .task(id: release?.id) { await loadEpisodes() }
    }

    @ViewBuilder
    private var content: some View {
        if let release {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: release.title)
                    .font(Self.titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // The metadata line is always present, even for a release with no pieces, so the panel's
                // height does not depend on what happens to be focused (see ``reservedMetadataLine``).
                if pieces(of: release).isEmpty {
                    Self.reservedMetadataLine
                } else {
                    metadataLine(for: release)
                }
            }
        }
    }

    /// An empty line in the metadata font. Reserving it keeps a release without genre, rating or episodes the
    /// same height as one with them, and lets the trailing tile's caption share the poster panel's geometry.
    static var reservedMetadataLine: some View {
        Text(verbatim: " ")
            .font(metaFont)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    /// One line of pieces joined by «·». The separator is drawn between the pieces that exist, so a release
    /// without a genre, rating or episodes simply has fewer of them — never an empty dot.
    ///
    /// The genre piece is a single name, not the release's whole list: the feed's `genres` array arrives in the
    /// service's own editorial order, and its first entry is the release's main genre — the same one the
    /// AndroidTV client shows. The full list still belongs to the detail screen.
    private func metadataLine(for release: Release) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(pieces(of: release).enumerated()), id: \.offset) { index, piece in
                if index > 0 {
                    Text(verbatim: "·")
                        .foregroundStyle(.tertiary)
                }
                view(for: piece)
            }
        }
        .font(Self.metaFont)
        .foregroundStyle(.secondary)
        // One line always: a wrapped tail changed the panel's height and, at the bottom of the page, moved the
        // whole rail when focus moved. Long metadata shrinks slightly rather than wrapping.
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private func view(for piece: Piece) -> some View {
        switch piece {
        case let .text(text):
            Text(verbatim: text)
        case let .rating(text):
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: Self.starSize, weight: .bold))
                    .foregroundStyle(Palette.accent)
                Text(verbatim: text)
                    .monospacedDigit()
            }
        case let .episodes(range):
            Text("home.info.episodes \(range)")
        case let .updated(phrase):
            Text("home.info.updated \(phrase)")
        case let .history(text):
            Text(verbatim: text)
        }
    }

    // MARK: Pieces

    private enum Piece {
        case text(String)
        case rating(String)
        case episodes(String)
        case updated(String)
        /// «Серия 3 · 63 %»: the episode the viewer stopped on and how far they got, already formatted.
        case history(String)
    }

    private func pieces(of release: Release) -> [Piece] {
        var pieces: [Piece] = []

        // First on purpose: on «Продолжить просмотр» the episode and the progress are the reason the viewer is
        // looking at this card, and the rest of the line describes the release.
        if let history {
            pieces.append(.history(historyText(history)))
        }

        let season = [release.year.map(String.init), release.season?.description]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        if !season.isEmpty {
            pieces.append(.text(season))
        }

        // The main genre only: `genres` arrives in the service's editorial order, so the first entry is the
        // release's main genre. No sorting, no filtering, no guessing — an empty array (or a first entry the
        // API left unnamed) simply drops the piece instead of borrowing a later genre.
        if let mainGenre = release.genres.first?.name, !mainGenre.isEmpty {
            pieces.append(.text(mainGenre))
        }

        // The same star the grid cards draw, and the same locale-aware number: «8,2» in Russian, «8.2» in English.
        if let rating = release.averageRating, rating > 0 {
            pieces.append(.rating(rating.formatted(.number.precision(.fractionLength(1)))))
        }

        // Announced episodes are not published episodes: only the detail endpoint can say «1-9», so until it
        // answers there is no piece at all rather than a guess. The range is shown only while it belongs to
        // the release on screen, so a late answer for the previous card can never leak under this title.
        if let episodes, episodesReleaseID == release.id {
            pieces.append(.episodes(episodeText(episodes)))
        }

        if let freshAt = release.freshAt {
            pieces.append(.updated(updatedText(freshAt)))
        }

        return pieces
    }

    /// «Серия 3 · 63 %», or «63 %» for a record that never stored its episode number.
    ///
    /// A release watched to the end says so instead of printing «100 %»: the bar already shows that the episode
    /// is complete, and the word is the fact the viewer cares about.
    ///
    /// Both parts come from the same ``ContinueWatchingMeta`` the bar is drawn from, so the number here and the
    /// width of the bar cannot disagree.
    private func historyText(_ history: ContinueWatchingMeta) -> String {
        if history.isFinished {
            guard let ordinal = history.episodeOrdinal else {
                return String(localized: "library.info.watched")
            }
            return String(format: String(localized: "library.info.episodeWatched"), Int64(ordinal))
        }
        guard let ordinal = history.episodeOrdinal else {
            return String(format: String(localized: "library.info.progress"), Int64(history.percent))
        }
        return String(
            format: String(localized: "library.info.episodeProgress"),
            Int64(ordinal),
            Int64(history.percent)
        )
    }

    private func episodeText(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound
            ? String(range.lowerBound)
            : "\(range.lowerBound)-\(range.upperBound)"
    }

    private func updatedText(_ date: Date) -> String {
        let relative = Formatters.relative.localizedString(for: date, relativeTo: .now)
        let clock = date.formatted(Formatters.clock)
        return "\(relative), \(clock)"
    }

    /// Time formatting is a system formatter, not a hand-built phrase: `RelativeDateTimeFormatter` gives
    /// «2 минуты назад» in the device language, and the clock is 24-hour HH:mm in the device locale.
    @MainActor
    private enum Formatters {
        static let relative: RelativeDateTimeFormatter = {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = .current
            formatter.unitsStyle = .full
            return formatter
        }()

        static let clock: Date.FormatStyle = .init(date: .omitted, time: .shortened)
            .hour(.twoDigits(amPM: .omitted))
            .minute(.twoDigits)
    }

    // MARK: Episodes

    private func loadEpisodes() async {
        episodes = nil
        episodesReleaseID = nil
        guard let release else { return }
        let started = Date.now
        Self.logger.debug("panel focus release=\(release.id, privacy: .public)")

        switch await episodeRanges.cachedRange(for: release) {
        case let .loaded(range):
            // The prefetch did its job: the range is shown in the same pass as the title, no dwell, no request.
            apply(range, to: release, since: started, source: "cached")
        case .inFlight:
            // A prefetch is already on the wire for this card; its answer is closer than a fresh request after
            // the dwell, so wait for it without spending another 400 ms.
            let range = await episodeRanges.range(for: release)
            apply(range, to: release, since: started, source: "in-flight")
        case .missing:
            do {
                try await Task.sleep(for: Self.dwell)
            } catch {
                return
            }
            Self.logger.debug(
                "panel dwell done release=\(release.id, privacy: .public) ms=\(Int(Date.now.timeIntervalSince(started) * 1000))"
            )
            let range = await episodeRanges.range(for: release)
            apply(range, to: release, since: started, source: "fetched")
        }
    }

    /// Publishes `range` only if the panel still belongs to `release`, so a late answer can never paint the
    /// previous card's range under the new title.
    private func apply(_ range: ClosedRange<Int>?, to release: Release, since started: Date, source: String) {
        guard !Task.isCancelled, self.release?.id == release.id else { return }
        episodesReleaseID = release.id
        episodes = range
        Self.logger.debug(
            "panel set release=\(release.id, privacy: .public) source=\(source, privacy: .public) ms=\(Int(Date.now.timeIntervalSince(started) * 1000))"
        )
    }

    // MARK: Probe

    /// Mirrors the visible panel as plain text for the UI tests, outside the `accessibilityHidden` subtree.
    @ViewBuilder
    private var probe: some View {
        if let release, let stamp = probeStamp(for: release) {
            stamp
        }
    }

    private func probeStamp(for release: Release) -> HomeProbeStamp? {
        guard let probeIdentifier else { return nil }
        return HomeProbe.text(probeIdentifier, value: plainText(of: release))
    }

    private func plainText(of release: Release) -> String {
        let metadata = pieces(of: release).map { piece in
            switch piece {
            case let .text(text):
                text
            case let .rating(text):
                // The visible panel draws the system star; the probe says the same thing in text.
                "★ \(text)"
            case let .episodes(range):
                String(localized: "home.info.episodes \(range)")
            case let .updated(phrase):
                String(localized: "home.info.updated \(phrase)")
            case let .history(text):
                text
            }
        }
        .joined(separator: " · ")
        return metadata.isEmpty ? release.title : "\(release.title) | \(metadata)"
    }
}
