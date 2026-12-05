import AniLibertyKit
import SwiftUI

/// Geometry of the episode panel behind «Смотреть».
///
/// The panel is one column: a 440 pt card (16:9, so 247.5 pt tall) inside 30 pt of padding on both sides,
/// and inside the list another 20 pt of side room for the focus lift. It ignores the safe area and keeps
/// 28 pt to the screen frame, so the glass reaches almost to the bezel and the content still clears it —
/// 28 (``outerInset``) + 30 (``inset``) on every side. Three and a half cards fit the height.
enum EpisodePanelMetrics {
    /// Width of the whole panel: the card, the padding on both sides and the lift's side room.
    static let width: CGFloat = 540
    /// Padding between the panel's glass edge and its content.
    static let inset: CGFloat = 30
    /// Side room between a card and the edge of the scrolling list.
    ///
    /// The platform's lift grows a card by about 7.7 %: 440 × 0.0385 ≈ 17 pt on every side. A list whose
    /// cards are exactly as wide as its content clips that growth at its leading edge — measured: the left
    /// corners came out square while the right ones were rounded — so the card is 440 pt inside 480 pt of
    /// content instead of filling it.
    static let listInset: CGFloat = 20
    static let cornerRadius: CGFloat = 36
    /// Gap between the panel and the frame of the screen. The panel ignores the safe area, so this is the
    /// whole distance to the bezel: on the 1920 × 1080 canvas the panel is 600 × 1024 and starts 28 pt in.
    static let outerInset: CGFloat = 28
    /// Room above the first card and below the last one. The platform's focus lift grows a card by about
    /// 7.7 % and overhangs its frame; without this reserve the scroll view would clip the focused card at
    /// the ends of the list, because there is nothing left to scroll.
    static let liftRoom: CGFloat = 24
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
    /// Whether an episode carries a watched mark.
    var isFinished: (UUID) -> Bool = { _ in false }
    /// Whether ▶❚❚ marks the focused episode; the settings switch decides.
    var isMarkingEnabled = false
    /// Called with the new watched state when the viewer presses ▶❚❚.
    var onToggleFinished: ((Episode, Bool) -> Void)?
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
                isFinished: isFinished,
                isMarkingEnabled: isMarkingEnabled,
                onToggleFinished: onToggleFinished,
                currentEpisodeID: currentEpisodeID,
                initialFocusEpisodeID: initialFocusEpisodeID,
                onSelect: onSelect,
                onClose: onClose
            )
            .padding(EpisodePanelMetrics.outerInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            // The panel hangs 28 pt from the bezel, not from the safe area: the space the owner asked to
            // stop losing lives exactly there.
            .ignoresSafeArea()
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
    /// Whether an episode carries a watched mark.
    var isFinished: (UUID) -> Bool = { _ in false }
    /// Whether ▶❚❚ marks the focused episode; the settings switch decides.
    var isMarkingEnabled = false
    /// Called with the new watched state when the viewer presses ▶❚❚.
    var onToggleFinished: ((Episode, Bool) -> Void)?
    /// Episode «Продолжить» would open, marked with the accent ring.
    var currentEpisodeID: UUID?
    /// Episode that owns focus when the panel opens: the one «Продолжить» would resume.
    let initialFocusEpisodeID: UUID?
    let onSelect: (Episode) -> Void
    let onClose: () -> Void

    @FocusState private var focusedEpisodeID: UUID?

    /// Outline of the panel: the glass, and the clip the scrolling list is held inside.
    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: EpisodePanelMetrics.cornerRadius, style: .continuous)
    }

    var body: some View {
        GlassEffectContainer(spacing: EpisodePanelMetrics.inset) {
            VStack(alignment: .leading, spacing: 18) {
                if episodes.isEmpty {
                    Text("detail.episodes.empty")
                        .font(DesignTokens.Typography.detailBody)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                } else {
                    episodeList
                }
            }
            .padding(EpisodePanelMetrics.inset)
            .frame(width: EpisodePanelMetrics.width)
            .frame(maxHeight: .infinity, alignment: .top)
            // The list scrolls, and a scroll view does not clip what it scrolls on tvOS: without this the
            // cards travel over the glass edge and paint outside the panel. The clip follows the panel's own
            // rounding, and the list's 20 pt side room plus 24 pt of lift room keep the focused card inside it.
            .clipShape(panelShape)
            .glassEffect(.regular, in: panelShape)
        }
        // Menu is the panel's only exit and must never reach the page behind it.
        .onExitCommand(perform: onClose)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.episodePanel")
        .onAppear(perform: takeInitialFocus)
    }

    /// One column of the usual cards. The padding around the list is the focus lift's reserve: above and
    /// below for its height, on the sides so the grown card is not clipped by the list's own edge.
    private var episodeList: some View {
        ScrollView(.vertical) {
            EpisodeGrid(
                episodes: episodes,
                identifier: "detail.episodeCard",
                columns: 1,
                focus: $focusedEpisodeID,
                playableQuality: playableQuality,
                progressFraction: progressFraction,
                isFinished: isFinished,
                currentEpisodeID: currentEpisodeID,
                canMark: isMarkingEnabled,
                onToggleFinished: onToggleFinished,
                onSelect: onSelect
            )
            .padding(.horizontal, EpisodePanelMetrics.listInset)
            .padding(.vertical, EpisodePanelMetrics.liftRoom)
        }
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
