import AniLibertyKit
import SwiftUI

/// «Медиатека»: what the viewer is in the middle of, what they kept, and what they filed into a collection —
/// rails in the same shape as «Главная» (ADR 0031), in the owner's order.
///
/// * «Продолжить просмотр» reads the positions stored on the device, so it is the one rail a signed-out
///   viewer sees. Each card carries a thin bar with the watched fraction of its episode.
/// * «Избранное» and the five collections come from the account endpoints and appear only with a session.
///   An empty collection draws nothing at all — an empty strip under a full one would read as a bug.
/// * One dead request stays inside its own rail; the others keep their cards.
///
/// The models are owned by ``LibraryStore`` above the tabs, so a section switch repaints the last answer
/// instead of loading it again (ADR 0028 §7).
struct LibraryView: View {
    /// Owned by the shell, so the rails survive the section being unloaded (ADR 0028 §7).
    let store: LibraryStore
    /// Owned by the shell, so the section survives its own view being recreated (ADR 0028 §7).
    @Binding var path: [ReleaseRoute]
    /// How large the viewer wants the posters. Read when the section appears: the setting can change in
    /// «Настройки» while this section is unloaded.
    @State private var posterScale = PosterScale.default
    @Environment(\.scenePhase) private var scenePhase

    /// Accessibility identifier of the screen, so the shell's tests can tell the section apart from «Главная».
    static let screenIdentifier = "library.screen"
    /// Card identifiers, one per rail family so a test can tell them apart.
    static let continueCardIdentifier = "library.continueCard"
    static let favoriteCardIdentifier = "library.favoriteCard"
    static let collectionCardIdentifier = "library.collectionCard"
    /// Identifier of the "nothing here yet" screen.
    static let emptyIdentifier = "library.empty"
    /// Identifier of the continue-watching rail.
    static let continueRailIdentifier = "library.rail.continue"

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AniTVBackground()
                content
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(Self.screenIdentifier)
            .overlay(alignment: .topLeading) { requestsProbe }
            .overlay(alignment: .topLeading) { refreshesProbe }
            .overlay(alignment: .topLeading) { sweepProbe }
            .navigationDestination(for: ReleaseRoute.self) { route in
                ReleaseDetailView(route: route)
            }
        }
        .task {
            posterScale = await PosterScaleStore().load()
        }
        .onAppear {
            // Started here, not in `.task`: the models outlive this view, and a cancelled `.task` would leave
            // them on the spinner (the mechanism spelled out in ``LatestReleasesViewModel``). `activate()`
            // only loads what has never loaded; keeping it current is the store's refresh loop, told about
            // the section's visibility below. That is what makes a second appearance cost nothing.
            store.activate()
            Task { await store.setVisible(scenePhase == .active) }
        }
        .onDisappear { Task { await store.setVisible(false) } }
        .onChange(of: scenePhase) { _, phase in
            Task { await store.setVisible(phase == .active) }
        }
    }

    // MARK: States

    /// Requests the section has issued, invisible and test-only (see ``LibraryProbe``).
    @ViewBuilder
    private var requestsProbe: some View {
        if LibraryProbe.isEnabled() {
            LibraryProbeStamp(
                identifier: LibraryProbe.requestsIdentifier,
                value: String(store.metrics.requests)
            )
        }
    }

    /// Outcome of the fixture sweep's self-check, invisible and test-only (see ``LibraryProbe``).
    @ViewBuilder
    private var sweepProbe: some View {
        if LibraryProbe.isEnabled() {
            LibraryProbeStamp(
                identifier: LibraryProbe.sweepIdentifier,
                value: LibraryProgressSeed.sweepCheckValue
            )
        }
    }

    /// Refresh cycles that did something, invisible and test-only (see ``LibraryProbe``).
    @ViewBuilder
    private var refreshesProbe: some View {
        if LibraryProbe.isEnabled() {
            LibraryProbeStamp(
                identifier: LibraryProbe.refreshesIdentifier,
                value: String(store.metrics.refreshes)
            )
        }
    }

    /// First paint is one skeleton, not seven: the rails are asked at once and the screen settles when every
    /// one of them has an answer. A rail that is still loading after that simply appears later.
    @ViewBuilder
    private var content: some View {
        if hasContent || anyFailed {
            rails
        } else if anyPending {
            LoadingStateView(message: "library.loading")
                .accessibilityIdentifier("library.loading")
        } else {
            EmptyStateView(title: "library.empty.title", message: "library.empty.message")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(Self.emptyIdentifier)
        }
    }

    private var hasContent: Bool {
        store.continueWatching.hasContent
            || store.favorites.hasContent
            || store.collections.contains(where: \.hasContent)
    }

    private var anyPending: Bool {
        store.continueWatching.isPending
            || store.favorites.isPending
            || store.collections.contains(where: \.isPending)
    }

    private var anyFailed: Bool {
        if case .failed = store.continueWatching.state {
            return true
        }
        return store.favorites.isFailed || store.collections.contains(where: \.isFailed)
    }

    // MARK: Rails

    private var rails: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DesignTokens.sectionSpacing) {
                continueRail
                rail(store.favorites)
                ForEach(store.collections) { collection in
                    rail(collection)
                }
            }
            .padding(.top, DesignTokens.screenTopInset)
            .padding(.bottom, 64)
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private var continueRail: some View {
        switch store.continueWatching.state {
        case .idle, .loading, .empty:
            EmptyView()
        case let .loaded(entries):
            HomeRail(
                title: "library.continue.title",
                releases: entries.map(\.release),
                history: historyByRelease(entries),
                scale: posterScale,
                cardIdentifier: Self.continueCardIdentifier,
                railIdentifier: Self.continueRailIdentifier,
                episodeRanges: store.episodeRanges,
                infoProbeIdentifier: LibraryProbe.continueInfoIdentifier,
                takesDefaultFocus: defaultFocusRail == Self.continueRailIdentifier,
                onSelect: open
            )
        case .failed:
            ErrorStateView(
                title: "library.failed.title",
                message: "library.failed.message",
                retry: { store.continueWatching.reload() }
            )
        }
    }

    /// One account rail. A rail without cards or without an account draws nothing; a failure is shown inside
    /// the rail itself, exactly like the favourites rail on «Главная».
    @ViewBuilder
    private func rail(_ rail: LibraryReleaseRail) -> some View {
        switch rail.state {
        case .idle, .loading, .signedOut, .empty:
            EmptyView()
        case let .loaded(releases):
            HomeRail(
                title: titleKey(for: rail),
                releases: releases,
                scale: posterScale,
                cardIdentifier: cardIdentifier(for: rail),
                railIdentifier: railIdentifier(for: rail),
                episodeRanges: store.episodeRanges,
                infoProbeIdentifier: infoProbeIdentifier(for: rail),
                takesDefaultFocus: defaultFocusRail == railIdentifier(for: rail),
                onSelect: open,
                onFocusIndexChange: { index in
                    rail.focusMoved(to: index)
                }
            )
        case let .failed(error):
            EmptyStateView(title: failureKey(for: rail), message: error.userMessageKey)
        }
    }

    // MARK: Rail facts

    /// The rail that takes the first focus, so the remote starts inside the content instead of the panel.
    private var defaultFocusRail: String? {
        if store.continueWatching.hasContent {
            return Self.continueRailIdentifier
        }
        if store.favorites.hasContent {
            return railIdentifier(for: store.favorites)
        }
        guard let first = store.collections.first(where: \.hasContent) else {
            return nil
        }
        return railIdentifier(for: first)
    }

    private func titleKey(for rail: LibraryReleaseRail) -> LocalizedStringKey {
        switch rail.kind {
        case .favorites: "library.favorites.title"
        case let .collection(collection): collection.libraryTitleKey
        }
    }

    private func failureKey(for rail: LibraryReleaseRail) -> LocalizedStringKey {
        switch rail.kind {
        case .favorites: "library.favorites.failed"
        case .collection: "library.collection.failed"
        }
    }

    private func cardIdentifier(for rail: LibraryReleaseRail) -> String {
        switch rail.kind {
        case .favorites: Self.favoriteCardIdentifier
        case let .collection(collection):
            // One identifier per collection, so a test can tell whose cards it is looking at.
            "\(Self.collectionCardIdentifier).\(collection.rawValue.lowercased())"
        }
    }

    private func railIdentifier(for rail: LibraryReleaseRail) -> String {
        "library.rail.\(railSuffix(rail))"
    }

    private func railSuffix(_ rail: LibraryReleaseRail) -> String {
        switch rail.kind {
        case .favorites: "favorites"
        case let .collection(collection): "collection.\(collection.rawValue.lowercased())"
        }
    }

    /// Watched progress of «Продолжить просмотр», keyed by release id: a record with no known length has none.
    private func historyByRelease(_ entries: [ContinueWatchingViewModel.Entry]) -> [Int: ContinueWatchingMeta] {
        var history: [Int: ContinueWatchingMeta] = [:]
        for entry in entries {
            if let meta = entry.meta {
                history[entry.release.id] = meta
            }
        }
        return history
    }

    /// Caption probe of an account rail, so a test can read what the panel says without VoiceOver.
    private func infoProbeIdentifier(for rail: LibraryReleaseRail) -> String? {
        switch rail.kind {
        case .favorites: LibraryProbe.favoritesInfoIdentifier
        case .collection: nil
        }
    }

    private func open(_ release: Release) {
        path.append(ReleaseRoute(release: release))
    }
}

private extension LibraryReleaseRail {
    /// Whether the rail ended on an error, which the screen shows instead of «Медиатека пуста».
    var isFailed: Bool {
        if case .failed = state {
            return true
        }
        return false
    }
}
