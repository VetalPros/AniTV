import AniLibertyKit
import SwiftUI

/// «Главная»: rails instead of a grid — the most recent releases, what changed in the viewer's favourites,
/// and what the service still expects to publish today (ADR 0031).
///
/// The rails and their models live in ``HomeStore``, owned by the shell above the tabs: `TabView` destroys
/// an unselected section, and with the models held here a return to «Главная» refetched behind a spinner.
/// Now the section repaints the last loaded state and refreshes it in the background. The rails load
/// concurrently, and a dead favourites request must not take the fresh-release rail with it.
struct HomeView: View {
    /// Owned by the shell, so the rails survive the section being unloaded (ADR 0028 §7).
    let store: HomeStore
    /// Owned by the shell, so the section survives its own view being recreated (ADR 0028 §7).
    @Binding var path: [ReleaseRoute]
    /// Switches the shell to «Расписание». The arrow tile at the end of «Ожидается сегодня» is a door to
    /// that section, so the intent travels up to the shell that owns the selection: it is not a route on
    /// this stack, because a pushed schedule would sit inside «Главная»'s back path.
    var openSchedule: () -> Void = {}
    /// How large the viewer wants the posters. Read when the section appears: the setting can change in
    /// «Настройки» while this section is unloaded.
    @State private var posterScale = PosterScale.default
    @Environment(\.scenePhase) private var scenePhase

    /// Accessibility identifier of the arrow tile that ends «Ожидается сегодня».
    static let openScheduleTileIdentifier = "home.openScheduleTile"

    private var latestModel: LatestReleasesViewModel {
        store.latest
    }

    private var favoritesModel: FavoritesUpdatesViewModel {
        store.favorites
    }

    private var expectedModel: ExpectedTodayViewModel {
        store.expected
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AniTVBackground()
                content
            }
            .navigationDestination(for: ReleaseRoute.self) { route in
                ReleaseDetailView(route: route)
            }
        }
        .task {
            posterScale = await PosterScaleStore().load()
        }
        .onAppear {
            // The rails start before anything else, all at once; a rail that already has content is left
            // alone. Starting them here, not in `.task`, keeps the requests independent of the section being
            // unloaded — that cancellation is what stalled the 2026-11-27 attempt.
            store.activate()
            Task { await store.setVisible(scenePhase == .active) }
        }
        .onDisappear { Task { await store.setVisible(false) } }
        .onChange(of: scenePhase) { _, phase in
            Task { await store.setVisible(phase == .active) }
        }
    }

    private var content: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DesignTokens.sectionSpacing) {
                latestRail
                favoritesRail
                // Third by the owner's decision: what the service still expects to publish today.
                expectedTodayRail
            }
            .padding(.top, DesignTokens.screenTopInset)
            .padding(.bottom, 64)
        }
        .scrollClipDisabled()
    }

    // MARK: Rails

    @ViewBuilder
    private var latestRail: some View {
        switch latestModel.state {
        case .idle, .loading:
            LoadingStateView(message: "latest.loading")
                // A test that returns to «Главная» proves the rails did not come back behind this spinner.
                .accessibilityIdentifier("home.loading")
        case let .loaded(releases):
            HomeRail(
                title: "home.latest.title",
                releases: releases,
                scale: posterScale,
                cardIdentifier: "latest.posterCard",
                railIdentifier: "home.rail.latest",
                episodeRanges: store.episodeRanges,
                infoProbeIdentifier: HomeProbe.latestInfoIdentifier,
                refreshProbe: RefreshProbe.stamp(RefreshProbe.latestIdentifier, date: latestModel.updatedAt),
                loadedCountProbe: HomeProbe.count(
                    HomeProbe.latestLoadedCountIdentifier,
                    count: latestModel.loadedCount
                ),
                takesDefaultFocus: true,
                onSelect: open,
                onFocusIndexChange: { index in
                    latestModel.focusMoved(to: index)
                }
            )
        case .empty:
            EmptyStateView(title: "latest.empty.title", message: "latest.empty.message")
                .padding(.horizontal, DesignTokens.screenInset)
        case let .failed(error):
            ErrorStateView(
                title: "latest.failed.title",
                message: error.userMessageKey,
                retry: { latestModel.reload() }
            )
            .padding(.horizontal, DesignTokens.screenInset)
        }
    }

    @ViewBuilder
    private var favoritesRail: some View {
        switch favoritesModel.state {
        case .idle, .loading, .signedOut, .empty:
            // No account, no rail: an empty strip under «Самое актуальное» would read as a bug.
            EmptyView()
        case let .loaded(releases):
            HomeRail(
                title: "home.favorites.title",
                releases: releases,
                scale: posterScale,
                cardIdentifier: "home.favoriteCard",
                railIdentifier: "home.rail.favorites",
                episodeRanges: store.episodeRanges,
                infoProbeIdentifier: HomeProbe.favoritesInfoIdentifier,
                refreshProbe: RefreshProbe.stamp(RefreshProbe.favoritesIdentifier, date: favoritesModel.updatedAt),
                onSelect: open
            )
        case let .failed(error):
            EmptyStateView(title: "home.favorites.failed", message: error.userMessageKey)
                .padding(.horizontal, DesignTokens.screenInset)
        }
    }

    /// The rail hides itself on an empty list: the service legitimately has nothing left to publish today, and
    /// an empty strip would read as a bug.
    @ViewBuilder
    private var expectedTodayRail: some View {
        switch expectedModel.state {
        case .idle, .loading, .empty:
            EmptyView()
        case let .loaded(releases):
            HomeRail(
                title: "home.expected.title",
                releases: releases,
                scale: posterScale,
                cardIdentifier: "home.expectedCard",
                railIdentifier: "home.rail.expected",
                episodeRanges: store.episodeRanges,
                infoProbeIdentifier: HomeProbe.expectedInfoIdentifier,
                onSelect: open,
                // The week is one arrow away: the section, not a route on this stack.
                trailingTile: HomeRailTrailingTile(
                    caption: "home.expected.openSchedule",
                    identifier: HomeView.openScheduleTileIdentifier,
                    action: openSchedule
                )
            )
        case let .failed(error):
            ErrorStateView(
                title: "home.expected.failed",
                message: error.userMessageKey,
                retry: { expectedModel.reload() }
            )
            .padding(.horizontal, DesignTokens.screenInset)
        }
    }

    private func open(_ release: Release) {
        path.append(ReleaseRoute(release: release))
    }
}
