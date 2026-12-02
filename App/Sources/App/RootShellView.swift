import AniLibertyKit
import SwiftUI

/// Top-level shell: the system sidebar and the sections it switches between (ADR 0028), with the account
/// as the panel's own header (ADR 0032).
///
/// The panel, its collapse-on-leave behaviour, its focus handling and its glass are the platform's; this
/// type owns which section is selected, the header's account read, and the profile cover. «Медиатека» sits
/// between «Расписание» and «Настройки»: what the viewer is watching, kept and filed, is content rather than
/// configuration, so it stays above the settings row.
struct RootShellView: View {
    private enum Section: Hashable {
        case search
        case home
        case catalog
        case schedule
        case library
        case settings
    }

    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: Section = RootShellView.initialSection
    /// Section paths live here, above the tabs, so a section keeps its stack when the tab is unloaded
    /// and reloaded (`ShellNavigationState`, ADR 0028 §7).
    @State private var navigation = ShellNavigationState()
    /// The «Главная» rails live above the tabs, so a section switch repaints what was already loaded
    /// instead of refetching behind a spinner (ADR 0028 §7, `HomeStore`).
    @State private var home = HomeStore()
    /// «Медиатека»'s rails live here for the same reason (`LibraryStore`).
    @State private var library = LibraryStore()
    /// «Расписание»'s week lives here for the same reason, and its own episode-range cache with it.
    @State private var schedule = ScheduleViewModel()
    @State private var account = SidebarProfileModel()
    /// The profile is a cover, not a section: the reference keeps it in the panel header, and a section
    /// that is also reachable from the header would put the same screen in two places.
    @State private var showsProfile = RootShellView.startsOnProfile

    /// Section to open on launch. Production always starts on «Главная»; a UI test may ask for another
    /// one with `-uiTestingSection <search|home|catalog|schedule|library|profile|settings>` so it can capture
    /// every screen without walking the focus engine into the panel. `profile` opens the cover instead of a tab.
    private static var initialSection: Section {
        switch requestedSection {
        case "search": .search
        case "catalog": .catalog
        case "schedule": .schedule
        case "library": .library
        case "settings": .settings
        default: .home
        }
    }

    private static var startsOnProfile: Bool {
        requestedSection == "profile"
    }

    private static var requestedSection: String {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-uiTestingSection"),
              arguments.index(after: flag) < arguments.endIndex
        else {
            return "home"
        }
        return arguments[arguments.index(after: flag)]
    }

    var body: some View {
        TabView(selection: $selection) {
            // `role: .search` is what pins the magnifier row above the sections, as in the reference.
            Tab("nav.search", systemImage: "magnifyingglass", value: Section.search, role: .search) {
                CatalogView(mode: .search, path: $navigation.search)
            }

            Tab("nav.home", systemImage: "house", value: Section.home) {
                HomeView(
                    store: home,
                    path: $navigation.home,
                    // The arrow tile at the end of «Ожидается сегодня» is a door to the week, not a route on
                    // this stack: the shell owns the selection, so the intent travels up to it.
                    openSchedule: { selection = .schedule }
                )
            }

            Tab("nav.catalog", systemImage: "square.grid.2x2", value: Section.catalog) {
                CatalogView(mode: .browse, path: $navigation.catalog)
            }

            Tab("nav.schedule", systemImage: "calendar", value: Section.schedule) {
                ScheduleView(store: schedule, path: $navigation.schedule)
            }

            Tab("nav.library", systemImage: "rectangle.stack", value: Section.library) {
                LibraryView(store: library, path: $navigation.library)
            }

            Tab("nav.settings", systemImage: "gearshape", value: Section.settings) {
                SettingsView(path: $navigation.settings)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewSidebarHeader {
            SidebarHeaderView(account: account) { showsProfile = true }
        }
        .fullScreenCover(isPresented: $showsProfile) {
            ProfileView(path: $navigation.profile)
                // Signing in or out happens inside the cover, and the header is the only place that shows
                // the result, so the account is re-read when the cover goes away. The home and library rails
                // are asked again too: the cover does not unload those sections, but the favourites and the
                // collections belong to that account.
                .onDisappear {
                    Task {
                        await account.reload()
                        home.sessionMayHaveChanged()
                        library.sessionMayHaveChanged()
                        // The only place signing in or out happens is inside this cover, so this is where the
                        // sync layer learns about it: a new session resumes a queue that stopped on `403` and
                        // merges the account's history, a removed one leaves the pending records alone.
                        await ProgressSyncService.shared.accountMayHaveChanged(isSignedIn: account.isSignedIn)
                    }
                }
        }
        .task {
            await account.reload()
            await resetSettingsIfAsked()
            // Once per activation and never on a timer: the account's positions are merged into the local
            // store before «Медиатека» is done loading, and the rail is told when something arrived.
            await ProgressSyncService.shared.syncOnActivation()
        }
        // A television app is suspended and resumed, not relaunched: coming back is a second activation, and
        // that is the only other moment the history is read.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await ProgressSyncService.shared.syncOnActivation() }
        }
        // «Медиатека» holds its own rails, and the screens that change them (a favourite, a collection, a
        // saved position) live in other sections or inside a pushed detail. The changes travel as the project's
        // existing broadcast signals, so a rail is right before the viewer returns to it — no relaunch, no
        // waiting for a timer.
        .onReceive(NotificationCenter.default.publisher(for: .anitvFavoritesChanged)) { _ in
            library.favoritesChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .anitvCollectionsChanged)) { _ in
            library.collectionsChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .anitvPlaybackProgressChanged)) { _ in
            library.playbackProgressChanged()
        }
    }

    /// Restores the playback switches and the poster size to their shipped defaults when a UI test asks for
    /// it. A test that changes a setting must not leave it for the next one.
    ///
    /// Progress syncing is one of those switches and ships on, so it is reset here too — a test that turns it
    /// off to check the local history must not leave the next launch with the account frozen.
    private func resetSettingsIfAsked() async {
        guard ProcessInfo.processInfo.arguments.contains("-uiTestingResetSettings") else { return }
        await PlaybackSettingsStore().save(.defaults)
        await PosterScaleStore().save(.default)
        ProgressSyncService.shared.setEnabled(ProgressSyncSettings.defaults.isEnabled)
    }
}

/// The panel's header: who is watching, and what time it is — the account entry point, as in the system TV
/// app. Selecting it opens the profile cover.
private struct SidebarHeaderView: View {
    let account: SidebarProfileModel
    let openProfile: () -> Void

    var body: some View {
        Button(action: openProfile) {
            HStack(spacing: 14) {
                avatar

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 21, weight: .semibold))
                        .lineLimit(1)
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 17))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shell.account")
        // A stable, language-independent signal for the UI tests: the header is the only place that knows
        // whether this TV is paired, and reading it here beats re-deriving it from screens.
        .accessibilityValue(Text(verbatim: accountStateValue))
    }

    @ViewBuilder
    private var avatar: some View {
        switch account.state {
        case let .signedIn(_, url?):
            RemoteImage(url: url)
                .frame(width: 44, height: 44)
                .clipShape(Circle())
        default:
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
        }
    }

    private var accountStateValue: String {
        switch account.state {
        case .signedIn: "signedIn"
        case .signedOut: "signedOut"
        case .loading, .failed: "unknown"
        }
    }

    private var title: LocalizedStringKey {
        switch account.state {
        case let .signedIn(name, _): .init(verbatim: name)
        case .signedOut: "shell.account.signIn"
        case .loading, .failed: "shell.account.profile"
        }
    }
}

/// `LocalizedStringKey` needs an explicit initialiser for a runtime string; this keeps the header's switch
/// readable instead of spreading `LocalizedStringKey(name)` over every branch.
private extension LocalizedStringKey {
    init(verbatim string: String) {
        self = LocalizedStringKey(string)
    }
}
