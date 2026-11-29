import AniLibertyKit
import Foundation
import Observation
import os

/// Drives «Расписание»: the week the service is airing, grouped into one rail per weekday.
///
/// The model is owned by the shell above the tabs (``RootShellView``) for the reason ADR 0028 §7 gives: a
/// `@State` model inside the section dies with the section and the return to «Расписание» would refetch 325 KB
/// behind a spinner every time. The request therefore runs in a task this type owns, and a cancelled one drops
/// the state back to `.idle` so the next visit can start over — the failure mode that stalled the first lifted
/// model in 2026-11-27.
///
/// The week moves slowly, so there is no timer. A section that appears with a week older than a minute
/// refreshes it in place; anything fresher is painted as it is and nothing goes on the wire.
@MainActor
@Observable
final class ScheduleViewModel {
    /// Every state the screen can be in. `empty` is a message of its own: a week with no airings is not a week
    /// with empty rails.
    enum State {
        case idle
        case loading
        case loaded([WeekDaySchedule])
        case empty
        case failed(AniLibertyError)
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Schedule")

    /// How old the week may be before the section reloads it on appearing. The same minute the other sections
    /// call "a while ago" (``AutoRefreshPolicy/defaultStaleAfter``) — far below the pace of a weekly schedule.
    static let staleAfter = AutoRefreshPolicy.defaultStaleAfter

    private(set) var state: State = .idle
    /// When the week on screen was last loaded; feeds the staleness rule.
    private(set) var updatedAt: Date?
    /// Session cache of the release episode ranges the caption panels ask for. «Расписание» has its own
    /// instance on purpose: it is a separate root of the same data, and sharing «Главная»'s would tie the two
    /// sections' lifetimes together for the saving of one detail request per title a viewer opens in both.
    let episodeRanges = EpisodeRangeStore()

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private var lastAttemptAt: Date?

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    // MARK: Lifecycle

    /// Called whenever the section appears: first load, or a refresh once the week is a minute old.
    ///
    /// A failure is asked again only when the viewer comes back after that minute; the error screen's own
    /// retry is the way out right away.
    func sectionAppeared() {
        switch state {
        case .idle:
            startLoad()
        case .loaded, .empty, .failed:
            guard isStale else { return }
            switch state {
            case .failed:
                startLoad()
            default:
                refreshInPlace()
            }
        case .loading:
            return
        }
    }

    /// Retry from the error state (the error screen's button), and the explicit reload of a loaded week.
    func reload() {
        startLoad()
    }

    private var isStale: Bool {
        guard let lastAttemptAt else { return true }
        return Date.now.timeIntervalSince(lastAttemptAt) >= Self.staleAfter
    }

    // MARK: Loading

    private func startLoad() {
        loadGeneration += 1
        let generation = loadGeneration
        loadTask?.cancel()
        lastAttemptAt = .now
        loadTask = Task { [weak self] in
            guard let self else { return }
            await load()
            finishLoad(generation)
        }
    }

    /// Refreshes without disturbing what is on screen: no spinner, and a failed request keeps the old week.
    private func refreshInPlace() {
        guard loadTask == nil else { return }
        loadGeneration += 1
        let generation = loadGeneration
        lastAttemptAt = .now
        loadTask = Task { [weak self] in
            guard let self else { return }
            await refresh()
            finishLoad(generation)
        }
    }

    /// Clears the bookkeeping of a finished load, and rescues a load that never produced a result.
    ///
    /// A cancelled request must not leave the screen on the spinner: an `.idle` state lets the next visit start
    /// over. The generation check keeps a replaced load from clearing its successor's task.
    private func finishLoad(_ generation: Int) {
        guard loadGeneration == generation else { return }
        loadTask = nil
        if case .loading = state {
            state = .idle
        }
    }

    private func load() async {
        state = .loading
        do {
            let week = try await fetchWeek()
            guard !Task.isCancelled else { return }
            updatedAt = .now
            state = week.isEmpty ? .empty : .loaded(week)
            Self.logger.info("Loaded \(week.count, privacy: .public) airing days")
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error("Schedule failed: \(String(describing: mapped), privacy: .public)")
            state = .failed(mapped)
        }
    }

    private func refresh() async {
        do {
            let week = try await fetchWeek()
            guard !Task.isCancelled else { return }
            updatedAt = .now
            state = week.isEmpty ? .empty : .loaded(week)
            Self.logger.info("Refreshed the week, \(week.count, privacy: .public) airing days")
        } catch {
            guard !Task.isCancelled else { return }
            // A refresh the viewer did not ask for never replaces a working week with an error screen.
            Self.logger
                .error(
                    "Schedule refresh failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
                )
        }
    }

    private func fetchWeek() async throws -> [WeekDaySchedule] {
        let entries = try await client.scheduleWeek()
        return WeekSchedule.days(from: entries)
    }
}
