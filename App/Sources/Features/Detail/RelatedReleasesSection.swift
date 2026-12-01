import AniLibertyKit
import SwiftUI

/// The «Связанные релизы» block: the franchise's aggregate line and a rail of its parts.
///
/// It is drawn only when the franchise has at least two parts — a single-part franchise says nothing
/// the page does not already show. The part the viewer is on is marked «Вы здесь» instead of inviting a
/// press that would reload the same screen; every other part calls ``onSelect`` so the host screen can
/// push its page.
///
/// The rail carries no caption under each poster, the same shape the «Главная» rails have (ADR 0043): one
/// block under the rail prints the title and one metadata line of the card the focus is on. It is built
/// from the release the franchise response already carries, so following the focus costs no request.
struct RelatedReleasesSection: View {
    let franchise: Franchise
    /// Release the viewer is on; its card carries the «Вы здесь» mark.
    let currentReleaseID: Int
    /// Opens another part of the franchise.
    let onSelect: (Release) -> Void

    /// Part the rail's focus is on; the panel under the rail follows it. `nil` until the rail is walked.
    @State private var focusedReleaseID: Int?

    /// One card's width: 300 pt shows four full posters on the 1080p canvas, the size of a rail on
    /// «Главная» rather than a row of thumbnails.
    private static let cardWidth: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            summaryLine
            rail
            infoPanel
        }
        // One focus section, like every block of the page: Down and Up jump between blocks instead of
        // hunting for the geometrically nearest neighbour.
        .focusSection()
    }

    /// The release the panel describes: the focused part, or the one the page is on before the rail is touched.
    private var panelRelease: Release? {
        let focused = franchise.releases.first { $0.releaseID == focusedReleaseID }?.release
        let current = franchise.releases.first { $0.releaseID == currentReleaseID }?.release
        return focused ?? current ?? franchise.releases.first?.release
    }

    @ViewBuilder
    private var infoPanel: some View {
        if let release = panelRelease {
            RelatedInfoPanel(release: release)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("detail.related.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
                .accessibilityIdentifier("detail.relatedTitle")
            Text("detail.related.parts \(franchise.partCount)")
                .font(DesignTokens.Typography.detailCallout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier("detail.relatedCount")
        }
    }

    /// «2019–2025 · 8 частей · 69 эпизодов · 32 часа 7 минут», with the pieces the service actually
    /// counted. Each number goes through the string catalogue's own plural rule; the parts are then
    /// joined into one line, which is why this is a `String` and not a concatenation of `Text`s.
    private var summaryLine: some View {
        Text(verbatim: summaryText)
            .font(DesignTokens.Typography.detailBody)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("detail.relatedSummary")
    }

    private var summaryText: String {
        var parts: [String] = []
        if let years = yearSpan {
            parts.append(years)
        }
        parts.append(String(localized: "detail.related.parts \(franchise.partCount)"))
        if let episodes = franchise.episodeCount {
            parts.append(String(localized: "detail.related.episodes \(episodes)"))
        }
        if let duration = durationText {
            parts.append(duration)
        }
        return parts.joined(separator: " · ")
    }

    /// `"2019–2025"`, or the single year when the franchise began and ended in it.
    private var yearSpan: String? {
        guard let range = franchise.yearRange else { return nil }
        if range.lowerBound == range.upperBound {
            return String(range.lowerBound)
        }
        return "\(range.lowerBound)–\(range.upperBound)"
    }

    /// Runtime as «32 часа 7 минут», or only the part the franchise actually has.
    private var durationText: String? {
        guard let seconds = franchise.durationSeconds else { return nil }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0, minutes > 0 {
            let hoursText = String(localized: "detail.related.hours \(hours)")
            let minutesText = String(localized: "detail.related.minutes \(minutes)")
            return "\(hoursText) \(minutesText)"
        }
        if hours > 0 {
            return String(localized: "detail.related.hours \(hours)")
        }
        guard minutes > 0 else { return nil }
        return String(localized: "detail.related.minutes \(minutes)")
    }

    /// The rail. It is a plain `ScrollView`: the platform scrolls a focused card into view, and a rail
    /// this short (a handful of parts) needs no paging, prefetching or hand-driven scroll.
    private var rail: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: DesignTokens.railSpacing) {
                ForEach(franchise.releases) { entry in
                    RelatedReleaseCard(
                        release: entry.release,
                        isCurrent: entry.releaseID == currentReleaseID,
                        focusedReleaseID: $focusedReleaseID,
                        action: { select(entry) }
                    )
                    .frame(width: Self.cardWidth)
                }
            }
            .padding(.horizontal, DesignTokens.screenInset)
            // The platform lift grows a 300 × 450 poster by about 7.7 % — 17 pt a side, measured at 20 pt on the
            // accessibility frame — and the rail keeps 22 pt on both edges: at 8 pt below, the focused card's
            // bottom corners were cut off by the rail's own bounds. The panel under the rail lost its own top
            // padding, so the title does not travel down with the room the lift needs.
            .padding(.top, 22)
            .padding(.bottom, 22)
        }
        // The section sits inside the page's own horizontal inset; the rail bleeds back out to the
        // display edges so posters scroll under the page margin, the way the home rails do.
        .padding(.horizontal, -DesignTokens.screenInset)
        .accessibilityIdentifier("detail.relatedRail")
    }

    private func select(_ entry: Franchise.Entry) {
        guard entry.releaseID != currentReleaseID else { return }
        onSelect(entry.release)
    }
}

/// One part of the franchise: its poster and the «Вы здесь» mark on the current release.
///
/// The title lives in the panel under the rail, not under the poster: a rail of captions reads as a wall of
/// text at ten-foot distance (ADR 0043).
private struct RelatedReleaseCard: View {
    let release: Release
    let isCurrent: Bool
    /// Part the rail's focus is on, published for the panel under it.
    var focusedReleaseID: Binding<Int?>
    let action: () -> Void

    @FocusState private var isFocused: Bool
    /// Reduce Motion switches the platform's lift off, so focus falls back to a drawn ring.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            artwork
        }
        .buttonStyle(PosterCardButtonStyle())
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
            guard focused else { return }
            focusedReleaseID.wrappedValue = release.id
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(release.title). \(release.subtitle)"))
        .accessibilityValue(isCurrent ? Text("detail.related.here") : Text(verbatim: ""))
        // The marked card publishes its own identifier so a test — and a VoiceOver query — can find the
        // part the page is on without matching a localised string.
        .accessibilityIdentifier(isCurrent ? "detail.relatedCurrentCard" : "detail.relatedCard")
    }

    private var artwork: some View {
        RemoteImage(url: release.posterURL)
            .aspectRatio(DesignTokens.posterAspectRatio, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if isCurrent {
                    hereBadge
                        .padding(12)
                }
            }
            .overlay { currentRing }
            .overlay { focusRing }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.55), radius: 12, y: 12)
            .hoverEffect(.lift, isEnabled: !reduceMotion)
    }

    /// Small copy of the accent capsule the hero uses for its flags; deliberately smaller than
    /// ``GlassBadge`` so it stays a mark on the poster instead of a label over it.
    private var hereBadge: some View {
        Text("detail.related.here")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassEffect(.regular.tint(Palette.accent.opacity(0.85)), in: Capsule())
            .accessibilityHidden(true)
    }

    /// The current part is outlined as well as marked: the ring survives a poster with a busy corner.
    private var currentRing: some View {
        RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
            .strokeBorder(Palette.accent.opacity(isCurrent ? 0.95 : 0), lineWidth: 3)
    }

    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }
}

/// One block under the related rail: the title and one metadata line of the card the focus is on.
///
/// It follows the «Главная» panel (ADR 0043) — same fonts, same 26 pt of clearance, same inert behaviour:
/// it takes no focus, lets presses through and stays out of the accessibility tree, because the card already
/// carries the title in its own label. Everything it prints comes from the release the franchise response
/// carries: no request is spent on a card the viewer merely walks over.
private struct RelatedInfoPanel: View {
    let release: Release

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: release.title)
                .font(RailInfoPanel.titleFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            metadata
        }
        .accessibilityHidden(true)
        // The remote must never stop on the panel: it follows the focus, it does not take it.
        .allowsHitTesting(false)
    }

    private enum Piece {
        case text(String)
        case rating(String)
        case episodes(String)
    }

    private var pieces: [Piece] {
        var pieces: [Piece] = []
        let season = [release.year.map(String.init), release.season?.description]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        if !season.isEmpty {
            pieces.append(.text(season))
        }
        // The main genre only, in the service's editorial order — the same rule the rails follow.
        if let mainGenre = release.genres.first?.name, !mainGenre.isEmpty {
            pieces.append(.text(mainGenre))
        }
        if let rating = release.averageRating, rating > 0 {
            pieces.append(.rating(rating.formatted(.number.precision(.fractionLength(1)))))
        }
        // Published episodes are not in the franchise payload; the announced count is what it carries, and the
        // piece is printed only when the service sent it.
        if let episodes = release.episodesTotal, episodes > 0 {
            pieces.append(.episodes(String(episodes)))
        }
        return pieces
    }

    @ViewBuilder
    private var metadata: some View {
        if pieces.isEmpty {
            RailInfoPanel.reservedMetadataLine
        } else {
            HStack(spacing: 10) {
                ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                    if index > 0 {
                        Text(verbatim: "·")
                            .foregroundStyle(.tertiary)
                    }
                    view(for: piece)
                }
            }
            .font(RailInfoPanel.metaFont)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func view(for piece: Piece) -> some View {
        switch piece {
        case let .text(text):
            Text(verbatim: text)
        case let .rating(text):
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Palette.accent)
                Text(verbatim: text)
                    .monospacedDigit()
            }
        case let .episodes(text):
            Text("home.info.episodes \(text)")
        }
    }
}
