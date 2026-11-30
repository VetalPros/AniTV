import AniLibertyKit
import AVKit
import SwiftUI
import UIKit

/// «Настройки»: the playback switches, their explanation, and the size of the posters on «Главная».
///
/// Thin on purpose — no networking, no models beyond the stores the Kit already provides. Every change is
/// written immediately, so leaving the tab by any path keeps it.
struct SettingsView: View {
    @State private var settings = PlaybackSettings.defaults
    @State private var posterScale = PosterScale.default
    /// Whether the Apple TV itself allows apps to ask for a display mode; `nil` until it is read.
    @State private var isFrameRateMatchingAllowed: Bool?
    @State private var isLoaded = false

    private let store: PlaybackSettingsStoring
    private let posterScaleStore: PosterScaleStoring

    init(
        store: PlaybackSettingsStoring = PlaybackSettingsStore(),
        posterScaleStore: PosterScaleStoring = PosterScaleStore()
    ) {
        self.store = store
        self.posterScaleStore = posterScaleStore
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 28) {
                // The shared header, so «Настройки» starts exactly where every other section does — the
                // shell has no top bar of its own to compensate for (ADR 0028).
                ScreenHeader(title: "screen.settings.title", subtitle: "screen.settings.subtitle")

                VStack(alignment: .leading, spacing: 28) {
                    Toggle("settings.openings", isOn: $settings.skipsOpenings)
                        .accessibilityIdentifier("settings.openings")
                    Toggle("settings.endings", isOn: $settings.skipsEndings)
                        .accessibilityIdentifier("settings.endings")
                    Toggle("settings.autoplay", isOn: $settings.autoplaysNextEpisode)
                        .accessibilityIdentifier("settings.autoplay")
                    Toggle("settings.matchesFrameRate", isOn: $settings.matchesDisplayFrameRate)
                        .accessibilityIdentifier("settings.matchesFrameRate")
                }
                .padding(.horizontal, DesignTokens.screenInset)

                VStack(alignment: .leading, spacing: 12) {
                    Text("settings.autoplay.caption")
                    Text("settings.matchesFrameRate.caption")
                    frameRateStatus
                    Text("settings.hint.caption")
                }
                .font(DesignTokens.Typography.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, DesignTokens.screenInset)

                posterSize

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.screen")
        .task { await load() }
        // The television's own switch can only be changed in the system settings, which an app cannot open on
        // tvOS: the line says what the box allows, and follows it while this screen is open.
        .onReceive(NotificationCenter.default.publisher(for: .AVDisplayManagerModeSwitchSettingsChanged)) { _ in
            Task { @MainActor in isFrameRateMatchingAllowed = readFrameRateMatchingSetting() }
        }
        .onChange(of: settings) { _, value in
            guard isLoaded else { return }
            Task { await store.save(value) }
        }
        .onChange(of: posterScale) { _, value in
            guard isLoaded else { return }
            Task { await posterScaleStore.save(value) }
        }
    }

    /// «Размер постеров на главной»: a heading and the six chips, in their own block so the two playback
    /// switches keep reading as one group.
    private var posterSize: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("settings.posterScale.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
            PosterScaleControl(selection: posterScale) { posterScale = $0 }
        }
        .padding(.horizontal, DesignTokens.screenInset)
        .padding(.top, 12)
    }

    /// What the Apple TV allows, as one line: matching happens on the box, not in the app.
    ///
    /// Only two states are drawn: allowed, or not allowed. An unread state (`nil`) shows the second one,
    /// because the app must not promise a switch it cannot confirm.
    private var frameRateStatus: some View {
        let key: LocalizedStringKey = isFrameRateMatchingAllowed == true
            ? "settings.matchesFrameRate.status.on"
            : "settings.matchesFrameRate.status.off"
        return Text(key)
            .accessibilityIdentifier("settings.matchesFrameRate.status")
    }

    @MainActor
    private func load() async {
        settings = await store.load()
        posterScale = await posterScaleStore.load()
        isFrameRateMatchingAllowed = readFrameRateMatchingSetting()
        isLoaded = true
    }

    /// Reads the television's own frame-rate switch from the window that draws this screen.
    ///
    /// tvOS publishes it on `AVDisplayManager`, which is reachable only through a window, and the window can
    /// briefly be missing while the shell swaps sections — hence the optional answer.
    @MainActor
    private func readFrameRateMatchingSetting() -> Bool? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return nil }
        return window.avDisplayManager.isDisplayCriteriaMatchingEnabled
    }
}
