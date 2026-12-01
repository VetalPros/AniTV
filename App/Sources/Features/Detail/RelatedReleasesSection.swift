import AniLibertyKit
import SwiftUI

/// The «Связанные релизы» block: the franchise's aggregate line and a rail of its parts.
///
/// It is drawn only when the franchise has at least two parts — a single-part franchise says nothing
/// the page does not already show. The part the viewer is on is marked «Вы здесь» instead of inviting a
/// press that would reload the same screen; every other part calls ``onSelect`` so the host screen can
/// push its page.
struct RelatedReleasesSection: View {
    let franchise: Franchise
    /// Release the viewer is on; its card carries the «Вы здесь» mark.
    let currentReleaseID: Int
    /// Opens another part of the franchise.
    let onSelect: (Release) -> Void

    /// One card's width. 220 pt keeps three full posters and a hint of the fourth on the 1080p canvas,
    /// which reads as a rail rather than a grid.
    private static let cardWidth: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            summaryLine
            rail
        }
        // One focus section, like every block of the page: Down and Up jump between blocks instead of
        // hunting for the geometrically nearest neighbour.
        .focusSection()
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
            LazyHStack(alignment: .top, spacing: DesignTokens.gridSpacing) {
                ForEach(franchise.releases) { entry in
                    RelatedReleaseCard(
                        release: entry.release,
                        isCurrent: entry.releaseID == currentReleaseID,
                        action: { select(entry) }
                    )
                    .frame(width: Self.cardWidth)
                }
            }
            .padding(.horizontal, DesignTokens.screenInset)
            // The platform lift grows a focused poster upwards; the rail keeps that room.
            .padding(.top, 20)
            .padding(.bottom, 8)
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

/// One part of the franchise: its poster, its title, and the «Вы здесь» mark on the current release.
private struct RelatedReleaseCard: View {
    let release: Release
    let isCurrent: Bool
    let action: () -> Void

    @FocusState private var isFocused: Bool
    /// Reduce Motion switches the platform's lift off, so focus falls back to a drawn ring.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                artwork
                caption
            }
        }
        .buttonStyle(PosterCardButtonStyle())
        .focused($isFocused)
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
            .overlay(alignment: .topLeading) {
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

    private var caption: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: release.title)
                .font(DesignTokens.Typography.cardTitle)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(verbatim: release.subtitle)
                .font(DesignTokens.Typography.cardMeta)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
