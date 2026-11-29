import AniLibertyKit
import SwiftUI

/// «Расписание»: the week the service is airing, one rail per weekday, each with the same caption panel the
/// home rails use (ADR 0031).
///
/// A day without entries draws nothing at all — no header, no strip — because the service legitimately has
/// nothing for a weekday, and an empty rail would read as a broken request. The service's own Russian
/// `publish_day.description` is deliberately not used: the app is localised into English too, so the weekday
/// names come from our catalogue (`weekday.1` … `weekday.7`).
///
/// Selecting a card pushes the release detail on the section's own stack, which the shell owns
/// (``ShellNavigationState/schedule``), so Back returns to the week the viewer left and a section switch keeps
/// the open release.
struct ScheduleView: View {
    /// Owned by the shell, so the week survives the section being unloaded (ADR 0028 §7).
    let store: ScheduleViewModel
    /// Owned by the shell, so the section survives its own view being recreated (ADR 0028 §7).
    @Binding var path: [ReleaseRoute]
    /// How large the viewer wants the posters. Read when the section appears: the setting can change in
    /// «Настройки» while this section is unloaded.
    @State private var posterScale = PosterScale.default

    /// Accessibility identifier of the screen, so the shell's tests can tell the section apart from «Главная».
    static let screenIdentifier = "schedule.screen"
    /// Accessibility identifier of a card on every day rail.
    static let cardIdentifier = "schedule.posterCard"

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AniTVBackground()
                content
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(Self.screenIdentifier)
            .navigationDestination(for: ReleaseRoute.self) { route in
                ReleaseDetailView(route: route)
            }
        }
        .task {
            posterScale = await PosterScaleStore().load()
        }
        .onAppear {
            store.sectionAppeared()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .idle, .loading:
            LoadingStateView(message: "schedule.loading")
                .accessibilityIdentifier("schedule.loading")
        case let .loaded(week):
            weekRails(week)
        case .empty:
            EmptyStateView(title: "schedule.empty.title", message: "schedule.empty.message")
        case let .failed(error):
            ErrorStateView(
                title: "schedule.failed.title",
                message: error.userMessageKey,
                retry: { store.reload() }
            )
        }
    }

    private func weekRails(_ week: [WeekDaySchedule]) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DesignTokens.sectionSpacing) {
                ScreenHeader(title: "screen.schedule.title", subtitle: "screen.schedule.subtitle")
                ForEach(week) { day in
                    HomeRail(
                        title: weekdayTitle(day.day),
                        releases: day.releases,
                        scale: posterScale,
                        cardIdentifier: Self.cardIdentifier,
                        railIdentifier: "schedule.rail.day\(day.day)",
                        episodeRanges: store.episodeRanges,
                        // The first day of the week that has anything on it is where a fresh section starts.
                        takesDefaultFocus: day.id == week.first?.id,
                        onSelect: open
                    )
                }
            }
            .padding(.bottom, 64)
        }
        .scrollClipDisabled()
    }

    /// Weekday name from our own catalogue, never the service's Russian label: the app is not monolingual.
    private func weekdayTitle(_ day: Int) -> LocalizedStringKey {
        // A `String`, not a string literal, so the result is looked up as the key `weekday.1` rather than
        // becoming a format string with a placeholder in it.
        LocalizedStringKey("weekday." + String(day))
    }

    private func open(_ release: Release) {
        path.append(ReleaseRoute(release: release))
    }
}
