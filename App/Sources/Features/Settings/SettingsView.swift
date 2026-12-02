import AniLibertyKit
import AVKit
import SwiftUI
import UIKit

/// «Настройки»: the two-level screen the system settings of the Apple TV inspired — a list of sections, then
/// a page per section with the icon and prose on the left and the capsule rows on the right.
///
/// The section path is a binding into ``ShellNavigationState``: `TabView` may unload this view when another
/// section is selected, and an open section must come back with the tab, the same rule every other section
/// follows (ADR 0028 §7).
///
/// Thin on purpose — no networking, no models beyond the stores the Kit already provides. Every change is
/// written immediately, so leaving the tab by any path keeps it.
struct SettingsView: View {
    /// Section currently open, owned by the shell so it survives a switch to another tab.
    @Binding var path: [SettingsSection]

    @State private var settings = PlaybackSettings.defaults
    @State private var posterScale = PosterScale.default
    /// The one progress-sync instance of the process: the switch, the queue and the «нужен вход» line all
    /// read and write it.
    @State private var progressSync = ProgressSyncService.shared
    /// Whether the Apple TV itself allows apps to ask for a display mode; `nil` until it is read.
    @State private var isFrameRateMatchingAllowed: Bool?
    @State private var isLoaded = false

    private let store: PlaybackSettingsStoring
    private let posterScaleStore: PosterScaleStoring

    init(
        path: Binding<[SettingsSection]>,
        store: PlaybackSettingsStoring = PlaybackSettingsStore(),
        posterScaleStore: PosterScaleStoring = PosterScaleStore()
    ) {
        _path = path
        self.store = store
        self.posterScaleStore = posterScaleStore
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AniTVBackground()
                SettingsRootPage { section in
                    path.append(section)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.screen")
            .navigationDestination(for: SettingsSection.self) { section in
                ZStack {
                    AniTVBackground()
                    page(for: section)
                }
            }
        }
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

    @ViewBuilder
    private func page(for section: SettingsSection) -> some View {
        switch section {
        case .playback:
            PlaybackSettingsPage(settings: $settings, frameRateStatus: frameRateStatus)
        case .sync:
            SyncSettingsPage(
                isOn: progressSync.isEnabled,
                needsSignIn: progressSync.state == .awaitingSignIn,
                onToggle: { progressSync.setEnabled(!progressSync.isEnabled) }
            )
        case .appearance:
            AppearanceSettingsPage(scale: posterScale) { scale in
                posterScale = scale
            }
        case .about:
            AboutSettingsPage()
        }
    }

    /// What the Apple TV allows, as one line: matching happens on the box, not in the app.
    ///
    /// Only two states are drawn: allowed, or not allowed. An unread state (`nil`) shows the second one,
    /// because the app must not promise a switch it cannot confirm.
    private var frameRateStatus: LocalizedStringKey {
        isFrameRateMatchingAllowed == true
            ? "settings.matchesFrameRate.status.on"
            : "settings.matchesFrameRate.status.off"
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

// MARK: - Root

/// The four sections, each a row that leads one level deeper. Focus starts on the first row; Down walks the
/// column, Select opens a section.
struct SettingsRootPage: View {
    let onOpen: (SettingsSection) -> Void

    @FocusState private var focusedSection: SettingsSection?

    var body: some View {
        SettingsPageScaffold(
            title: "screen.settings.title",
            symbol: .monogram,
            explanation: "settings.root.explanation"
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                ForEach(SettingsSection.allCases) { section in
                    SettingsButtonRow(
                        identifier: section.rowIdentifier,
                        title: section.titleKey,
                        isFocused: focusedSection == section
                    ) {
                        focusedSection = section
                        onOpen(section)
                    }
                    .focused($focusedSection, equals: section)
                }
            }
            .defaultFocus($focusedSection, .playback, priority: .userInitiated)
        }
    }
}

// MARK: - Playback

/// «Воспроизведение»: the four switches the player reads, with the explanation under the row that needs it.
struct PlaybackSettingsPage: View {
    @Binding var settings: PlaybackSettings
    let frameRateStatus: LocalizedStringKey

    @FocusState private var focusedRow: String?

    var body: some View {
        SettingsPageScaffold(
            title: SettingsSection.playback.titleKey,
            symbol: SettingsSection.playback.symbol,
            explanation: SettingsSection.playback.explanationKey
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                SettingsGroupLabel(title: "settings.group.defaults")

                toggle("settings.openings", title: "settings.openings", isOn: $settings.skipsOpenings)
                toggle("settings.endings", title: "settings.endings", isOn: $settings.skipsEndings)
                SettingsCaption(text: "settings.hint.caption", identifier: "settings.hint.caption")

                toggle("settings.autoplay", title: "settings.autoplay", isOn: $settings.autoplaysNextEpisode)
                SettingsCaption(text: "settings.autoplay.caption", identifier: "settings.autoplay.caption")

                SettingsGroupLabel(title: "settings.group.system")
                    .padding(.top, 6)

                toggle(
                    "settings.matchesFrameRate",
                    title: "settings.matchesFrameRate",
                    isOn: $settings.matchesDisplayFrameRate
                )
                SettingsCaption(
                    text: "settings.matchesFrameRate.caption",
                    identifier: "settings.matchesFrameRate.caption"
                )
                SettingsStatusLine(text: frameRateStatus, identifier: "settings.matchesFrameRate.status")
            }
            .defaultFocus($focusedRow, "settings.openings", priority: .userInitiated)
        }
    }

    private func toggle(_ identifier: String, title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        SettingsToggleRow(
            identifier: identifier,
            title: title,
            isOn: isOn.wrappedValue,
            isFocused: focusedRow == identifier
        ) {
            isOn.wrappedValue.toggle()
        }
        .focused($focusedRow, equals: identifier)
    }
}

// MARK: - Sync

/// «Синхронизация»: one switch, its explanation, and the sign-in line only when the account refused a write.
struct SyncSettingsPage: View {
    let isOn: Bool
    let needsSignIn: Bool
    let onToggle: () -> Void

    @FocusState private var focusedRow: String?

    var body: some View {
        SettingsPageScaffold(
            title: SettingsSection.sync.titleKey,
            symbol: SettingsSection.sync.symbol,
            explanation: SettingsSection.sync.explanationKey
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                SettingsGroupLabel(title: "settings.group.account")

                SettingsToggleRow(
                    identifier: "settings.progressSync",
                    title: "settings.progressSync",
                    isOn: isOn,
                    isFocused: focusedRow == "settings.progressSync"
                ) {
                    onToggle()
                }
                .focused($focusedRow, equals: "settings.progressSync")

                SettingsCaption(
                    text: "settings.progressSync.caption",
                    identifier: "settings.progressSync.caption"
                )

                if needsSignIn {
                    Text("settings.progressSync.signIn")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 30)
                        .accessibilityIdentifier("settings.progressSync.state")
                }
            }
            .defaultFocus($focusedRow, "settings.progressSync", priority: .userInitiated)
        }
    }
}

// MARK: - Appearance

/// «Внешний вид»: one row, and the native menu behind it. Six chips became one value row — the menu is the
/// same surface the release screen uses for collections, opened by Select, with the system checkmark.
struct AppearanceSettingsPage: View {
    let scale: PosterScale
    let onSelect: (PosterScale) -> Void

    @FocusState private var focusedRow: String?

    private static let rowIdentifier = "settings.posterScale.row"

    var body: some View {
        SettingsPageScaffold(
            title: SettingsSection.appearance.titleKey,
            symbol: SettingsSection.appearance.symbol,
            explanation: SettingsSection.appearance.explanationKey
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                Menu {
                    ForEach(PosterScale.allCases) { scale in
                        Button {
                            onSelect(scale)
                        } label: {
                            menuLabel(for: scale)
                        }
                        .accessibilityIdentifier("settings.posterScale.\(scale.rawValue)")
                    }
                } label: {
                    SettingsRowLabel(
                        title: "settings.posterScale.title",
                        trailing: .valueAndChevron(scale.titleKey),
                        isFocused: focusedRow == Self.rowIdentifier,
                        isOn: false
                    )
                }
                .buttonStyle(SettingsRowButtonStyle())
                .focusEffectDisabled()
                .focused($focusedRow, equals: Self.rowIdentifier)
                .accessibilityIdentifier(Self.rowIdentifier)
                .accessibilityLabel(Text("settings.posterScale.title"))
                .accessibilityValue(Text(scale.titleKey))
            }
            .defaultFocus($focusedRow, Self.rowIdentifier, priority: .userInitiated)
        }
    }

    /// One menu row; the size the viewer already has carries the system checkmark.
    @ViewBuilder
    private func menuLabel(for scale: PosterScale) -> some View {
        if scale == self.scale {
            Label(scale.titleKey, systemImage: "checkmark")
                .accessibilityValue(Text("settings.posterScale.selected"))
        } else {
            Text(scale.titleKey)
        }
    }
}

// MARK: - About

/// «Об этом приложении»: version, the unofficial-client line and the licence. No external links: nothing in
/// this build opens a browser reliably on tvOS, and a row that does nothing is worse than no row.
struct AboutSettingsPage: View {
    @FocusState private var focusedRow: String?

    var body: some View {
        SettingsPageScaffold(
            title: SettingsSection.about.titleKey,
            symbol: SettingsSection.about.symbol,
            explanation: SettingsSection.about.explanationKey
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                SettingsInfoRow(
                    identifier: "settings.about.version",
                    title: "settings.about.version",
                    value: Text(verbatim: AppInfo.version),
                    isFocused: focusedRow == "settings.about.version"
                )
                .focused($focusedRow, equals: "settings.about.version")

                SettingsInfoRow(
                    identifier: "settings.about.client",
                    title: "settings.about.client",
                    value: Text("settings.about.unofficial"),
                    isFocused: focusedRow == "settings.about.client"
                )
                .focused($focusedRow, equals: "settings.about.client")

                SettingsInfoRow(
                    identifier: "settings.about.license",
                    title: "settings.about.license",
                    value: Text(verbatim: "MIT"),
                    isFocused: focusedRow == "settings.about.license"
                )
                .focused($focusedRow, equals: "settings.about.license")
            }
            .defaultFocus($focusedRow, "settings.about.version", priority: .userInitiated)
        }
    }
}

extension PosterScale {
    /// The localised «130 %» of one step, shared by the row's value and the menu's rows.
    var titleKey: LocalizedStringKey {
        switch self {
        case .percent100: "settings.posterScale.100"
        case .percent110: "settings.posterScale.110"
        case .percent120: "settings.posterScale.120"
        case .percent130: "settings.posterScale.130"
        case .percent140: "settings.posterScale.140"
        case .percent150: "settings.posterScale.150"
        }
    }
}
