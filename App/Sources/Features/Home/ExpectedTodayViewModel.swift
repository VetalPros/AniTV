import AniLibertyKit
import Foundation
import Observation
import os

/// Drives the «Ожидается сегодня» rail: what the service's own calendar still has to publish today.
///
/// The model is owned by ``HomeStore`` above the tabs (ADR 0028 §7) and runs its request in a task it owns,
/// for the reason spelled out in ``LatestReleasesViewModel``. The answer is ~185 KB with `no-cache` and no
/// validator, so it is fetched once per visibility activation and then on a fifteen-minute timer — never on
/// a shorter cadence and never twice in a row.
@MainActor
@Observable
final class ExpectedTodayViewModel {
    /// The rail's own states. `empty` hides the rail: the service legitimately has nothing left for today.
    enum State {
        case idle
        case loading
        case loaded([Release])
        case empty
        case failed(AniLibertyError)
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "ExpectedToday")

    private(set) var state: State = .idle

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private lazy var refreshLoop = RefreshLoop(
        policy: AutoRefreshPolicy.make(kind: .expectedToday)
    ) { [weak self] in
        await self?.refreshIfVisible()
    }

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    // MARK: Auto-refresh

    /// Tells the loop whether the rail is on display and the app is in the foreground.
    func setVisible(_ visible: Bool) async {
        await refreshLoop.setVisible(visible)
    }

    /// Stops the timer, e.g. when the scene goes to the background.
    func stopAutoRefresh() {
        refreshLoop.stop()
    }

    /// Reloads without disturbing what the viewer is looking at, keeping the ids on screen in their order.
    private func refreshIfVisible() async {
        guard case let .loaded(current) = state else {
            if case .empty = state {
                await refreshInPlace(current: [])
            }
            return
        }
        await refreshInPlace(current: current)
    }

    private func refreshInPlace(current: [Release]) async {
        do {
            let snapshot = try await client.scheduleNow()
            guard !Task.isCancelled else { return }
            let releases = TodayScheduleFilter.releases(from: snapshot.today)
            let merged = RailContentMerge.merging(releases, into: current)
            state = merged.isEmpty ? .empty : .loaded(merged)
            Self.logger.info("Refreshed \(merged.count, privacy: .public) expected releases")
        } catch {
            guard !Task.isCancelled else { return }
            // A background refresh never replaces a working rail with an error: the viewer did not ask.
            Self.logger
                .error(
                    "Expected refresh failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
                )
        }
    }

    /// Loads once per app run; a loaded rail is repainted as it is instead of being fetched again.
    func loadIfNeeded() {
        guard case .idle = state, loadTask == nil else { return }
        startLoad()
    }

    /// Cancels any in-flight request and starts a fresh one (the retry action).
    func reload() {
        startLoad()
    }

    private func startLoad() {
        loadGeneration += 1
        let generation = loadGeneration
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            await load()
            finishLoad(generation)
        }
    }

    /// Clears the bookkeeping of a finished load, and rescues a load that never produced a result.
    ///
    /// A cancelled request must not leave the rail on the spinner: an `.idle` state lets the next visit
    /// start over. The generation check keeps a replaced load from clearing its successor's task.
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
            let snapshot = try await client.scheduleNow()
            guard !Task.isCancelled else { return }
            let releases = TodayScheduleFilter.releases(from: snapshot.today)
            state = releases.isEmpty ? .empty : .loaded(releases)
            Self.logger.info("Loaded \(releases.count, privacy: .public) expected releases")
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error("Expected releases failed: \(String(describing: mapped), privacy: .public)")
            state = .failed(mapped)
        }
    }
}
