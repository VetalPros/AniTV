import AniLibertyKit
import SwiftUI

/// Geometry of the episode panel behind «Смотреть».
///
/// The card is deliberately **not** shrunk for the panel: it is the same card the detail screen and the
/// old picker drew, 578.67 pt wide on the 1920 pt canvas — `(1920 − 2·72 − 2·20) / 3`. The panel is one
/// column of those cards, so it is about a third of the screen wide.
enum EpisodePanelMetrics {
    /// Width of the whole panel, a third of the 1920 pt canvas.
    static let width: CGFloat = 640
    /// Padding between the panel's glass edge and its content.
    static let inset: CGFloat = 30
    static let cornerRadius: CGFloat = 36
    /// Gap between the panel and the screen edges. The panel floats rather than touching the bezel, the
    /// same way the other glass surfaces on the app do.
    static let outerInset: CGFloat = 32
    /// Room above the first card and below the last one. The platform's focus lift grows a card by about
    /// 7.7 % and overhangs its frame; without this reserve the scroll view would clip the focused card at
    /// the ends of the list, because there is nothing left to scroll.
    static let liftRoom: CGFloat = 36
}

/// The panel and the scrim that dims the page under it, ready to be presented over the release screen.
///
/// The two are presented as one cover so the platform keeps the focus inside it: focus never travels out of
/// a presented view controller, which is what a panel hanging over a still-visible page needs. The page stays
/// on screen underneath because the cover is transparent, and the panel slides in from the trailing edge on
/// its own once presented.
struct EpisodePanelOverlay: View {
    let episodes: [Episode]
    let playableQuality: (Episode) -> StreamQuality?
    var progressFraction: (UUID) -> Double? = { _ in nil }
    var currentEpisodeID: UUID?
    let initialFocusEpisodeID: UUID?
    let onSelect: (Episode) -> Void
    let onClose: () -> Void

    /// Drives the slide and the scrim. Set on the first frame after the cover appears.
    @State private var isPresented = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let slide = Animation.easeOut(duration: 0.25)

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(isPresented ? 0.55 : 0)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            EpisodePanel(
                episodes: episodes,
                playableQuality: playableQuality,
                progressFraction: progressFraction,
                currentEpisodeID: currentEpisodeID,
                initialFocusEpisodeID: initialFocusEpisodeID,
                onSelect: onSelect,
                onClose: onClose
            )
            .padding(.vertical, EpisodePanelMetrics.outerInset)
            .padding(.trailing, EpisodePanelMetrics.outerInset)
            .offset(x: isPresented ? 0 : EpisodePanelMetrics.width + EpisodePanelMetrics.outerInset)
        }
        .onAppear {
            guard !isPresented else { return }
            if reduceMotion {
                isPresented = true
            } else {
                withAnimation(Self.slide) { isPresented = true }
            }
        }
    }
}

/// The episode panel behind «Смотреть»: a Liquid Glass column on the right with the release's episodes in
/// their usual cards.
///
/// The panel is the content of a transparent cover presented over the detail page (see ``EpisodePanelOverlay``),
/// so the page stays visible under the scrim and the focus cannot leave the panel while it is up. Menu closes
/// it; selecting a card hands the episode back to the screen, which starts playback only after the cover is
/// gone, so the player never races the slide.
struct EpisodePanel: View {
    let episodes: [Episode]
    let playableQuality: (Episode) -> StreamQuality?
    /// Watched fraction of an episode, `nil` when it was never played.
    var progressFraction: (UUID) -> Double? = { _ in nil }
    /// Episode «Продолжить» would open, marked with the accent ring.
    var currentEpisodeID: UUID?
    /// Episode that owns focus when the panel opens: the one «Продолжить» would resume.
    let initialFocusEpisodeID: UUID?
    let onSelect: (Episode) -> Void
    let onClose: () -> Void

    @FocusState private var focusedEpisodeID: UUID?

    var body: some View {
        GlassEffectContainer(spacing: EpisodePanelMetrics.inset) {
            VStack(alignment: .leading, spacing: 18) {
                header
                if episodes.isEmpty {
                    Text("detail.episodes.empty")
                        .font(DesignTokens.Typography.detailBody)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                } else {
                    episodeList
                }
                hint
            }
            .padding(EpisodePanelMetrics.inset)
            .frame(width: EpisodePanelMetrics.width)
            .frame(maxHeight: .infinity, alignment: .top)
            .glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: EpisodePanelMetrics.cornerRadius, style: .continuous)
            )
        }
        // Menu is the panel's only exit and must never reach the page behind it.
        .onExitCommand(perform: onClose)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.episodePanel")
        .onAppear(perform: takeInitialFocus)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("detail.episodes.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
            Text("detail.episodes.count \(episodes.count)")
                .font(DesignTokens.Typography.detailCallout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.episodePanel.count")
        }
        .accessibilityElement(children: .combine)
    }

    /// One column of the usual cards. The padding above and below the list is the focus lift's reserve.
    private var episodeList: some View {
        ScrollView(.vertical) {
            EpisodeGrid(
                episodes: episodes,
                identifier: "detail.episodeCard",
                columns: 1,
                focus: $focusedEpisodeID,
                playableQuality: playableQuality,
                progressFraction: progressFraction,
                currentEpisodeID: currentEpisodeID,
                onSelect: onSelect
            )
            .padding(.vertical, EpisodePanelMetrics.liftRoom)
        }
    }

    /// One line of remote help: what Select and Menu do while the panel is up.
    private var hint: some View {
        Text("detail.episodes.hint")
            .font(DesignTokens.Typography.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityIdentifier("detail.episodePanel.hint")
    }

    /// Claims focus for the episode «Продолжить» would resume, or the first playable one.
    ///
    /// The assignment is repeated after the slide-in: the focus engine drops requests made while the panel
    /// is still animating, which is exactly when this runs.
    private func takeInitialFocus() {
        guard let target = initialFocusEpisodeID ?? episodes.first(where: { playableQuality($0) != nil })?.id
        else {
            return
        }
        Task {
            focusedEpisodeID = target
            try? await Task.sleep(for: .milliseconds(400))
            focusedEpisodeID = target
        }
    }
}
