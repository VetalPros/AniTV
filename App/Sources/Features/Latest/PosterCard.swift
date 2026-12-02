import AniLibertyKit
import SwiftUI

/// Presentation of a poster tile.
///
/// The six-column grid («Каталог», «Поиск») draws the compact pair of metrics; a «Главная» rail draws the
/// size the viewer picked in «Настройки», 244…366 pt wide (``PosterScale``), and every other number — the
/// caption, the rating star, the flags, the gaps — follows it in proportion. Everything else about the tile
/// — corner radius, focus effect, shadow — stays shared, so a rail poster still reads as the same card.
enum PosterCardStyle {
    case grid
    case rail(PosterScale)

    /// Tile geometry. The grid is pinned to the compact edge, which is exactly the 17/15 pair the six-column
    /// layout has always drawn; a rail interpolates between the two edges owned by the Kit.
    var metrics: PosterMetrics {
        switch self {
        case .grid: PosterScale.percent100.metrics
        case let .rail(scale): scale.metrics
        }
    }

    var titleFont: Font {
        .system(size: metrics.titleSize, weight: .semibold)
    }

    var metaFont: Font {
        .system(size: metrics.metaSize)
    }

    var starSize: CGFloat {
        metrics.starSize
    }

    /// Flags are drawn below their nominal size so they do not fight the artwork; the rail keeps the same
    /// ratio against its tile instead of letting a 14 pt capsule shrink against 366 pt of art.
    var badgeScale: CGFloat {
        metrics.badgeScale
    }

    var badgeInset: CGFloat {
        metrics.badgeInset
    }

    /// Gap between the artwork and the caption block.
    var captionSpacing: CGFloat {
        metrics.captionSpacing
    }

    /// Gap between the title and the metadata line.
    var detailsSpacing: CGFloat {
        metrics.detailsSpacing
    }
}

/// A focus slot a container owns, so it can put focus on one of its cards itself.
///
/// A rail keeps a single `@FocusState<Int?>` and gives every card its index. The card then reads its focus
/// from that shared state instead of a private one, which is what lets the rail move focus back to the first
/// poster without the viewer pressing Left over and over. A card uses *either* this slot *or* its own
/// `@FocusState` — never both: two `.focused` modifiers on one button would fight over the same view.
struct FocusInput {
    /// The owner's focus state.
    let binding: FocusState<Int?>.Binding
    /// The value that means "this card holds focus".
    let value: Int
}

/// Focusable poster tile: artwork, flag badges, title and metadata line.
///
/// The focus treatment is the platform's own: `.hoverEffect(.lift)` rides on the **artwork**, so the system's
/// plate and its scale stay on the poster and never wash the title or the rating line. The card no longer
/// grows or rings itself — a hand-drawn ring next to the system plate read as two effects fighting (ADR 0042).
///
/// The button is the poster and the caption is its sibling, not a child of the button's label. That is not
/// cosmetic: the hover effect's container becomes the button's accessibility frame, so with the caption
/// inside the button the element's frame collapsed to the poster (412.5 × 589 pt instead of 672.5) and
/// VoiceOver would highlight the poster while reading the title. With the caption outside, the element that
/// wraps both reports the whole card again.
struct PosterCard: View {
    let release: Release
    var style: PosterCardStyle = .grid
    var takesDefaultFocus: Bool = false
    /// Accessibility identifier this card publishes; a rail passes its own so tests can tell rails apart.
    var identifier = "latest.posterCard"
    /// Whether the title and rating block is drawn under the artwork.
    ///
    /// «Главная» hides it: a rail there has one caption panel for the focused card (``RailInfoPanel``), and a
    /// caption under every poster would repeat it dozens of times. The catalogue grid keeps it.
    var showsCaption = true
    /// Watched fraction of this card's episode, or `nil` when the card has no history behind it.
    ///
    /// Only «Продолжить просмотр» passes a value: it draws a thin bar along the foot of the poster and reports
    /// the same number as the card's accessibility value. Every other card passes nothing and keeps its shape.
    var progressFraction: Double?
    /// Called when focus enters or leaves the card, so a rail can follow the viewer's attention.
    var onFocusChange: (Bool) -> Void = { _ in }
    /// External focus slot, set only when the enclosing rail wants to move focus to this card itself.
    var focus: FocusInput?
    let action: () -> Void

    @FocusState private var isFocused: Bool
    /// Reduce Motion switches the platform effect off, because its lift is a scale animation. Focus then has
    /// to be shown some other way, or the setting would make it invisible — see ``focusRing``.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: style.captionSpacing) {
            focusablePoster
            if showsCaption {
                details
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(release.title). \(release.subtitle)"))
        .accessibilityValue(Text(verbatim: progressValue))
        .accessibilityIdentifier(identifier)
        // One change signal for both owners: the card's own state, or the slot its rail handed down. Reading
        // the slot through the computed property keeps a single `onChange` instead of one per focus mode.
        .onChange(of: holdsFocus) { _, focused in
            onFocusChange(focused)
        }
    }

    /// The poster button, wired to whichever focus state owns this card. Only one branch is built, so the
    /// button never carries two `.focused` modifiers.
    @ViewBuilder
    private var focusablePoster: some View {
        if let focus {
            if takesDefaultFocus {
                posterButton
                    .focused(focus.binding, equals: focus.value)
                    .defaultFocus(focus.binding, focus.value)
            } else {
                posterButton
                    .focused(focus.binding, equals: focus.value)
            }
        } else {
            posterButton
                .focused($isFocused)
                .defaultFocus($isFocused, takesDefaultFocus)
        }
    }

    private var posterButton: some View {
        Button(action: action) {
            artwork
        }
        .buttonStyle(PosterCardButtonStyle())
    }

    /// Whether focus is on this card right now, whichever state owns it. A rail card appears already focused
    /// after the rail jumps to it, so `isFocused` alone would not be reported by `onChange` in that case.
    private var holdsFocus: Bool {
        if let focus {
            return focus.binding.wrappedValue == focus.value
        }
        return isFocused
    }

    private var artwork: some View {
        RemoteImage(url: release.posterURL)
            .aspectRatio(DesignTokens.posterAspectRatio, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                badges.padding(style.badgeInset)
            }
            .overlay(alignment: .bottom) {
                progressBar
            }
            .overlay {
                focusRing
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous))
            // The resting shadow stays: it separates a poster from the backdrop at rest, and the platform's
            // lift draws its own shadow on focus, so a focus-sized one of ours would only double it.
            .shadow(color: .black.opacity(0.55), radius: 12, y: 12)
            .hoverEffect(.lift, isEnabled: !reduceMotion)
    }

    /// Static focus cue for Reduce Motion, where the platform effect is switched off. With motion allowed
    /// the system draws the focus treatment and this draws nothing.
    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }

    /// How much of the episode was watched, as the card's accessibility value.
    ///
    /// The bar itself is drawn inside a card that ignores its children, so this string is what VoiceOver reads
    /// — and what a UI test can assert without measuring pixels.
    private var progressValue: String {
        guard let progressFraction else {
            return ""
        }
        let fraction = min(max(progressFraction, 0), 1)
        return "\(Int((fraction * 100).rounded()))%"
    }

    /// Watched fraction of a «Продолжить просмотр» card: a thin bar along the foot of the poster.
    ///
    /// Built only when a fraction arrives, so the other rails keep the poster's exact height and shape. The
    /// bar sits under the badge overlay and before the clip, so its ends follow the card's corner radius.
    @ViewBuilder
    private var progressBar: some View {
        if let progressFraction {
            GeometryReader { container in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.black.opacity(0.55))
                    Rectangle()
                        .fill(Palette.accent)
                        .frame(width: container.size.width * min(max(progressFraction, 0), 1))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
    }

    /// Access flags only. «Онгоинг» is deliberately absent here: the owner reads it on the release screen,
    /// where the hero still carries the badge; on a poster it only covered artwork.
    private var badges: some View {
        HStack(spacing: 6) {
            if release.isBlockedByGeo {
                GlassBadge(title: "badge.geo", systemImage: "globe")
            } else if release.isBlockedByCopyrights {
                GlassBadge(title: "badge.copyright", systemImage: "lock")
            }
        }
        .scaleEffect(style.badgeScale, anchor: .topLeading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: style.detailsSpacing) {
            Text(verbatim: release.title)
                .font(style.titleFont)
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if let rating = release.averageRating {
                    Image(systemName: "star.fill")
                        .font(.system(size: style.starSize, weight: .bold))
                        .foregroundStyle(Palette.accent)
                    Text(verbatim: rating.formatted(.number.precision(.fractionLength(1))))
                        .font(style.metaFont)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(verbatim: release.subtitle)
                        .font(style.metaFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
