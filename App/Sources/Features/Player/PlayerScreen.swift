import AniLibertyKit
import SwiftUI

/// Full-screen playback: system player, the single skip hint, failure surface and the exit path back to the
/// detail screen.
struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    /// Episode, source and the release's playable episode list, resolved by the detail screen.
    private let request: PlaybackRequest
    @State private var model: PlayerModel?
    /// Set while the exit path is writing the final position, so the screen cannot be dismissed twice.
    @State private var isLeaving = false

    init(request: PlaybackRequest) {
        self.request = request
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            if let model {
                player(for: model)
                failureOverlay(for: model)
                episodeProbe(for: model)
            }
        }
        .task {
            await prepareModel()
        }
        .onDisappear {
            // A dismissal this screen did not start (the system, the app going away): save what can be saved.
            guard !isLeaving else { return }
            Task { await model?.stop() }
        }
        .onExitCommand(perform: leave)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.screen")
        // Announced by VoiceOver and asserted by the UI tests: the stream the player is running.
        .accessibilityValue(Text(verbatim: qualityDescription))
    }

    /// Stream the player is running, exposed to VoiceOver and to the UI tests.
    private var qualityDescription: String {
        guard let model else { return "unknown" }
        return "\(model.selectedQuality.rawValue)p"
    }

    private func player(for model: PlayerModel) -> some View {
        PlayerViewController(
            player: model.player,
            matchesDisplayFrameRate: model.settings.matchesDisplayFrameRate,
            qualities: model.sources.map(\.quality),
            selectedQuality: model.selectedQuality,
            onSelectQuality: model.selectQuality,
            staff: model.request.info?.members ?? [],
            canPlayPrevious: model.canPlayPrevious,
            canPlayNext: model.canPlayNext,
            onPlayPrevious: model.playPrevious,
            onPlayNext: model.playNext,
            episodeOrdinal: model.request.episode.ordinal,
            hint: model.hint,
            onHintSkip: model.performHintAction,
            onHintWatch: model.dismissHint
        )
        .ignoresSafeArea()
    }

    /// Leaves the player once the final position is in the store.
    ///
    /// The release screen reads the progress the moment this cover is gone, so the last write has to be
    /// finished before the dismissal starts: a write left running behind the dismissal can land after the
    /// screen has asked, and «Продолжить» then stays hidden until the screen is opened again. The wait is the
    /// store write itself, not a delay.
    @MainActor
    private func leave() {
        guard !isLeaving else { return }
        isLeaving = true
        Task {
            await model?.stop()
            dismiss()
        }
    }

    /// Reads the settings once and starts the session with them.
    ///
    /// The player never watches ``PlaybackSettingsStore``: changing a switch in another tab while the player
    /// is open is out of scope, because the segment the viewer is in would have to be re-evaluated mid-flight.
    private func prepareModel() async {
        guard model == nil else { return }
        let settings = await PlaybackSettingsStore().load()
        let created = PlayerModel(request: request, settings: settings)
        model = created
        created.start()
    }

    /// Invisible marker a UI test reads to see which episode the player is running.
    ///
    /// The same shape as `RefreshProbe`: it carries the state in its accessibility value, draws nothing and is
    /// only built when a test asks for it, so it can never reach a television in production.
    @ViewBuilder
    private func episodeProbe(for model: PlayerModel) -> some View {
        if PlayerTestOverrides.exposesProbe() {
            PlayerEpisodeProbe(
                ordinal: model.request.episode.ordinal,
                title: model.request.episodeTitle,
                hasReachedEnd: model.hasReachedEnd,
                segmentEnd: model.activeSkip?.end
            )
        }
    }

    @ViewBuilder
    private func failureOverlay(for model: PlayerModel) -> some View {
        if let playbackError = model.playbackError {
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 42, weight: .regular))
                    .foregroundStyle(Palette.accent)
                Text("player.failed.title")
                    .font(DesignTokens.Typography.sectionTitle)
                    .foregroundStyle(.white)
                Text(verbatim: playbackError)
                    .font(DesignTokens.Typography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("player.close", action: leave)
                    .buttonStyle(.glassProminent)
            }
            .padding(.horizontal, 56)
            .padding(.vertical, 44)
            .frame(maxWidth: 860)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}
