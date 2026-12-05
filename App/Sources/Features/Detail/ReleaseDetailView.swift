import AniLibertyKit
import SwiftUI

/// Width the synopsis occupies, reported from a background reader so the truncation rule is measured
/// against the real layout instead of a guess.
private struct SynopsisWidthPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Detail screen: hero with cover and title, metadata, genres, expandable synopsis and the play action for
/// the preferred stream.
///
/// «Смотреть» opens the episode panel over the page rather than a picker screen: the cards stay the size the
/// viewer already knows, and the release underneath stays where it was.
struct ReleaseDetailView: View {
    @State private var model: ReleaseDetailViewModel
    @State private var playbackTarget: PlaybackRequest?
    /// Whether the episode panel is over the page.
    @State private var isPanelPresented = false
    /// Episode chosen in the panel; playback starts once the panel has left the screen.
    @State private var pendingPlayback: PlaybackRequest?
    /// Whether ▶❚❚ in the episode panel marks an episode, read from «Настройки» when the screen appears.
    @State private var isEpisodeMarkingEnabled = EpisodeMarkingSettings.defaults.isEnabled
    /// Another part of the same franchise, chosen in «Связанные релизы»; the page pushes it itself.
    @State private var relatedSelection: ReleaseRoute?
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focusedControl: DetailHeroAction?

    /// Width the synopsis is actually laid out at, reported by the text itself. It feeds the
    /// truncation measurement, so the toggle only exists when there is something to reveal.
    @State private var synopsisWidth: CGFloat = 0

    /// The screen refetches on its own, so at push time it usually has nothing focusable yet. When
    /// the hero finally appears the focus engine has already dropped focus, and on tvOS a Menu
    /// press with nothing focused is handled by the system, which backgrounds the app instead of
    /// popping back to the feed. The screen therefore claims focus itself as soon as it can.
    init(route: ReleaseRoute) {
        _model = State(initialValue: ReleaseDetailViewModel(route: route))
    }

    var body: some View {
        ZStack {
            AniTVBackground(posterURL: model.posterURL)
            content
            if DetailTestOverrides.exposesProbe() {
                DetailDecisionProbe(model: model)
            }
        }
        .task { await model.loadIfNeeded() }
        // Read once, when the screen appears: the panel cannot be open while «Настройки» is, so the answer
        // cannot change under the viewer while the cards are up.
        .task { isEpisodeMarkingEnabled = EpisodeMarkingSettingsStore().load() }
        // Back from the player or from another tab: the heart has to match the site again. Focus moves
        // deliberately do not trigger this.
        .onAppear {
            Task { await model.account.loadFavoritesState() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.account.loadFavoritesState() }
        }
        // The episode panel is a transparent cover: the page stays visible under it, and a presented view
        // controller is the only focus boundary the platform offers, so the remote cannot walk out of the
        // panel into the hero or the sidebar while it is up.
        .fullScreenCover(
            isPresented: $isPanelPresented,
            onDismiss: {
                if let request = pendingPlayback {
                    pendingPlayback = nil
                    playbackTarget = request
                } else {
                    // Menu closed the panel: the focus goes back to «Смотреть».
                    restorePlayFocus()
                }
            },
            content: {
                EpisodePanelOverlay(
                    episodes: model.episodes,
                    playableQuality: playbackQuality(for:),
                    progressFraction: model.watchedFraction(for:),
                    isFinished: model.isEpisodeFinished(_:),
                    isMarkingEnabled: isEpisodeMarkingEnabled,
                    onToggleFinished: { episode, finished in
                        Task { await model.setEpisodeFinished(finished, episode: episode) }
                    },
                    currentEpisodeID: model.resumeEpisodeID,
                    initialFocusEpisodeID: model.pickerInitialEpisodeID,
                    onSelect: playEpisode,
                    onClose: { isPanelPresented = false }
                )
                .presentationBackground(.clear)
            }
        )
        .fullScreenCover(
            item: $playbackTarget,
            onDismiss: {
                // The player cover is gone and the detail is frontmost again, but nothing holds
                // focus yet. Without this the next Menu is handled by the system and backgrounds the
                // app instead of popping the screen (ADR 0012).
                takeDefaultFocus()
                Task {
                    await model.refreshResumeProgress()
                    await model.account.loadFavoritesState()
                }
            },
            content: { request in
                PlayerScreen(request: request)
            }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            LoadingStateView(message: "detail.loading")
        case let .failed(error):
            ErrorStateView(
                title: "detail.failed.title",
                message: error.userMessageKey,
                retry: { Task { await model.reload() } }
            )
            .frame(maxHeight: .infinity)
        case let .loaded(release):
            loaded(release)
        }
    }

    /// The screen is one long scroll view: the hero and the synopsis have to be reachable with Down/Up
    /// from the remote. The episodes are not on this page any more — they live in the panel behind
    /// «Смотреть».
    ///
    /// Do not add `.scrollClipDisabled()` here. It makes the scroll view report its content as
    /// visible, so the focus engine believes the whole page is on screen: Down never leaves the
    /// hero and the rest of the page is unreachable.
    private func loaded(_ release: Release) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 48) {
                ReleaseHeroView(
                    release: release,
                    model: model,
                    focus: $focusedControl,
                    onResume: { playbackTarget = model.resumeRequest },
                    onPlay: openPanel,
                    onFavorite: { Task { await model.account.toggleFavorite() } }
                )
                synopsisSection
                ReleaseExtraSections(release: release) { related in
                    relatedSelection = ReleaseRoute(release: related)
                }
                .navigationDestination(item: $relatedSelection) { route in
                    ReleaseDetailView(route: route)
                }
            }
            .padding(.horizontal, DesignTokens.screenInset)
            .padding(.top, 36)
            .padding(.bottom, 88)
        }
        .accessibilityIdentifier("detail.screen")
        .onPreferenceChange(SynopsisWidthPreference.self) { width in
            synopsisWidth = width
        }
        .defaultFocus($focusedControl, defaultControl, priority: .userInitiated)
        .onAppear(perform: takeDefaultFocus)
    }

    // MARK: Episode panel

    /// Opens the episode panel: a transparent cover with the panel sliding in from the right.
    private func openPanel() {
        isPanelPresented = true
    }

    /// Hands the chosen episode to the cover's dismissal. The player is presented by `onDismiss`, once the
    /// panel is really gone, so the two transitions never fight over the screen.
    private func playEpisode(_ episode: Episode) {
        guard let request = model.playbackRequest(for: episode) else { return }
        pendingPlayback = request
        isPanelPresented = false
    }

    /// Puts focus back on «Смотреть» after the panel is gone: with the focus dropped, the next Menu is
    /// handled by the system and backgrounds the app instead of popping the screen (ADR 0012). The engine
    /// drops an assignment made in the same turn as the dismissal, so it is repeated after the transition.
    private func restorePlayFocus() {
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            focusedControl = .play
            try? await Task.sleep(for: .milliseconds(400))
            focusedControl = .play
        }
    }

    // MARK: Focus

    /// The control that owns focus when the screen opens: continuing is the likelier intent when the
    /// viewer has been here before, otherwise the primary action, otherwise the synopsis toggle when
    /// there is nothing playable but something to expand. Focus must land somewhere — with an empty
    /// focus environment Menu backgrounds the app instead of popping the screen (ADR 0012), so
    /// `.play` is the fallback even when it is disabled.
    private var defaultControl: DetailHeroAction {
        if model.resumeRequest != nil {
            return .resume
        }
        if model.isPlayable {
            return .play
        }
        return isSynopsisClipped ? .synopsisToggle : .play
    }

    /// Asks for focus once the content is in the hierarchy. The assignment is made on the next turn
    /// of the run loop because the push transition is often still running when the hero appears and
    /// the focus engine drops requests made during it.
    private func takeDefaultFocus() {
        Task {
            // The resume decision arrives with the release, a beat after the screen appears. Waiting
            // for it means focus lands on «Продолжить» when there is progress to continue, instead of
            // landing on «Смотреть» and making the viewer's first press a correction.
            loading: for _ in 0 ..< 40 {
                switch model.state {
                case .idle, .loading:
                    try? await Task.sleep(for: .milliseconds(50))
                case .loaded, .failed:
                    break loading
                }
            }
            let control = defaultControl
            focusedControl = control
            try? await Task.sleep(for: .milliseconds(400))
            focusedControl = control
        }
    }

    // MARK: Synopsis

    private var synopsisSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("detail.synopsis.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
            Text(verbatim: model.synopsis)
                .font(DesignTokens.Typography.detailSynopsis)
                .foregroundStyle(.secondary)
                .lineSpacing(SynopsisFitting.lineSpacing)
                .lineLimit(isSynopsisCollapsed ? SynopsisFitting.collapsedLines : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: SynopsisWidthPreference.self, value: proxy.size.width)
                    }
                }
                .accessibilityIdentifier("detail.synopsisText")
            if isSynopsisClipped {
                Button(model.isDescriptionExpanded ? "detail.synopsis.collapse" : "detail.synopsis.expand") {
                    withAnimation(DesignTokens.Motion.reveal) {
                        model.toggleDescriptionExpanded()
                    }
                }
                .buttonStyle(.glass)
                .focused($focusedControl, equals: .synopsisToggle)
                // Up from the synopsis returns to the hero's primary action. Without this the engine
                // picks whichever button happens to be geometrically closest, which is not «Смотреть».
                .onMoveCommand { direction in
                    guard direction == .up else { return }
                    focusedControl = defaultControl == .synopsisToggle ? .play : defaultControl
                }
                .accessibilityIdentifier("detail.synopsisToggle")
            }
        }
        .focusSection()
    }

    /// Whether the collapsed synopsis would really be cut off at the width it is rendered with.
    private var isSynopsisClipped: Bool {
        SynopsisFitting.isClipped(model.synopsis, width: synopsisWidth)
    }

    private var isSynopsisCollapsed: Bool {
        isSynopsisClipped && !model.isDescriptionExpanded
    }

    // MARK: Playback

    private func playbackQuality(for episode: Episode) -> StreamQuality? {
        StreamResolver.preferredSource(for: episode)?.quality
    }
}
