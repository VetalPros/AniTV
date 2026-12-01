import AniLibertyKit
import SwiftUI

/// One episode of the grid: the preview fills the card, a scrim carries the text, the length sits in a
/// pill in the corner.
///
/// The card is deliberately not focus-generic: a screen that does not care lets every card own its focus,
/// while the episode panel needs to decide which card starts focused. Both cases are served by ``focus``,
/// which the panel passes and the other screens leave `nil`.
///
/// Focus is the platform's lift on the **preview**, the same treatment a poster card gets (ADR 0042). The
/// watched bar, the length pill and the grey-out of an unplayable episode are drawn outside the hovered
/// subtree, so the effect can neither move nor wash them; the card itself no longer scales or draws a white
/// ring. The «Продолжить» ring and the Reduce Motion ring *are* inside it: they have to travel with the card
/// and sit exactly on its edge, which only holds while they rise with it.
///
/// The lift takes a snapshot of the hovered view, and that snapshot does not inherit `clipShape` — a focused
/// card came out with square corners while its neighbours kept the rounding. `.contentShape(.hoverEffect:)`
/// hands the system the same rounded rectangle as the shape of the effect, so the lift keeps the corners.
struct EpisodeCard: View {
    let episode: Episode
    let playableQuality: StreamQuality?
    /// Accessibility identifier of the card, asserted by the UI tests.
    var identifier = "detail.episodeCard"
    /// Watched fraction of this episode in `0...1`, or `nil` when it was never played.
    var progressFraction: Double?
    /// Whether this is the episode «Продолжить» would open.
    var isCurrent = false
    /// Focus owner when a parent screen decides where focus starts.
    var focus: FocusState<UUID?>.Binding?

    let action: () -> Void

    @FocusState private var innerFocused: Bool
    /// Reduce Motion switches the platform effect off; the ring below then carries focus on its own.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Whether the card is focused, whichever focus owner the screen uses.
    private var isFocused: Bool {
        if let focus {
            return focus.wrappedValue == episode.id
        }
        return innerFocused
    }

    /// Preview cards are wide: 16:9 matches the artwork the API ships.
    private static let aspectRatio: CGFloat = 16.0 / 9.0

    private var isPlayable: Bool {
        playableQuality != nil
    }

    var body: some View {
        if let focus {
            card.focused(focus, equals: episode.id)
        } else {
            card.focused($innerFocused)
        }
    }

    /// Outline of the card: the preview, every overlay inside the lift and the focus effect share it.
    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
    }

    private var card: some View {
        Button(action: action) {
            poster
                .overlay { unavailableDim }
                .overlay(alignment: .bottom) { progressBar }
                .overlay(alignment: .bottomTrailing) { durationPill }
        }
        .buttonStyle(PosterCardButtonStyle())
        .disabled(!isPlayable)
        .opacity(isPlayable ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityValue(Text(verbatim: accessibilityValue))
        .accessibilityIdentifier(identifier)
    }

    /// The preview, and the only view that carries the focus effect.
    private var poster: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: episode.previewURL)
            // The scrim keeps the text legible over bright frames, like the site's cards.
            LinearGradient(
                colors: [.clear, .black.opacity(0.15), .black.opacity(0.8)],
                startPoint: .center,
                endPoint: .bottom
            )
            labels
            currentRing
            focusRing
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(cardShape)
        // The snapshot behind the lift follows this shape instead of the view's square bounds.
        .contentShape(.hoverEffect, cardShape)
        .hoverEffect(.lift, isEnabled: !reduceMotion)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: episode.displayTitle)
                .font(DesignTokens.Typography.episodeTitle)
                .foregroundStyle(.white)
                .lineLimit(1)
            // "N эпизод" with the number emphasised, like the catalogue: the two parts are separate
            // texts so the label stays localisable without markdown in the catalog.
            HStack(spacing: 5) {
                Text(verbatim: "\(episode.ordinal)")
                    .fontWeight(.bold)
                Text("detail.episodeLabel")
            }
            .font(DesignTokens.Typography.episodeMeta)
            .foregroundStyle(.white.opacity(0.8))
        }
        // The bottom padding leaves 10 pt of air above the watched bar, which sits at the bottom edge.
        .padding(.top, 16)
        .padding(.leading, 16)
        .padding(.trailing, 80)
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Episodes without a stream stay visible but cannot be selected, hence the grey-out.
    @ViewBuilder
    private var unavailableDim: some View {
        if !isPlayable {
            Color.black.opacity(0.55)
                .clipShape(cardShape)
        }
    }

    /// Thin watched-progress bar pinned to the bottom edge of the artwork.
    @ViewBuilder
    private var progressBar: some View {
        if let progressFraction {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.25))
                    Capsule()
                        .fill(Palette.accent)
                        .frame(width: max(6, proxy.size.width * progressFraction))
                }
            }
            .frame(height: 6)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .frame(maxHeight: .infinity, alignment: .bottom)
            // The card is one accessibility element, so the bar's state travels in its value.
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var durationPill: some View {
        if let duration = episode.localizedDuration {
            Text(verbatim: duration)
                .font(DesignTokens.Typography.episodePill)
                .foregroundStyle(.white)
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.7), in: Capsule())
                // Above the watched bar (10 pt inset, 6 pt tall), not through it.
                .padding(24)
        }
    }

    /// The episode «Продолжить» would open is marked, so the grid keeps telling the viewer where they
    /// actually are without a per-release position lie.
    private var currentRing: some View {
        cardShape
            .strokeBorder(Palette.accent.opacity(isCurrent ? 0.95 : 0), lineWidth: 3)
    }

    /// Static focus cue for Reduce Motion, where the platform effect is switched off. With motion allowed
    /// the system draws the focus treatment and this draws nothing.
    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            cardShape
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }

    /// VoiceOver hears the episode title, the ordinal and — when the episode cannot be played — why.
    private var accessibilityLabel: String {
        let base = "\(episode.displayTitle), \(episode.ordinal)"
        return isPlayable ? base : "\(base), \(String(localized: "episode.unavailable"))"
    }

    /// Watched percentage as the element's value, empty when the episode has no stored position.
    private var accessibilityValue: String {
        guard let progressFraction else { return "" }
        return "\(Int((progressFraction * 100).rounded()))%"
    }
}
