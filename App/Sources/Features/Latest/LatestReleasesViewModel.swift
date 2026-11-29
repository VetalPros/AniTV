import AniLibertyKit
import Foundation
import Observation
import os

/// Drives the «Самое актуальное» rail: one request per app run, background refreshes while the section is
/// on display, explicit reload on failure.
///
/// The model is owned by ``HomeStore`` above the tabs (ADR 0028 §7), so its request cannot be run from the
/// section's `.task`: `TabView` cancels that when the section is unloaded, and the 2026-11-27 attempt showed
/// what a cancelled load does to a model that survives the view — it stayed on `.loading` and the rail never
/// came back. The request therefore runs in a task this type owns, and a cancelled one returns to `.idle` so
/// the next visit can try again.
@MainActor
@Observable
final class LatestReleasesViewModel {
    /// Every state the screen can be in. `empty` is distinct from `loaded([])` on purpose: the
    /// catalogue being empty is a message, not a grid with nothing in it.
    enum State {
        case idle
        case loading
        case loaded([Release])
        case empty
        case failed(AniLibertyError)
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Latest")

    private(set) var state: State = .idle
    /// When the rail was last brought up to date; feeds the hidden UI-test probe.
    private(set) var updatedAt: Date?

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private lazy var refreshLoop = RefreshLoop(
        policy: AutoRefreshPolicy.make(kind: .latest)
    ) { [weak self] in
        await self?.refreshIfVisible()
    }

    init(client: AniLibertyClient = AniLibertyClient()) {
        self.client = client
    }

    // MARK: Auto-refresh

    /// Tells the loop whether the tab is on display and the app is in the foreground.
    func setVisible(_ visible: Bool) async {
        Self.logger.info("TEMP latest visible=\(visible, privacy: .public)")
        await refreshLoop.setVisible(visible)
    }

    /// Stops the timer, e.g. when the scene goes to the background.
    func stopAutoRefresh() {
        refreshLoop.stop()
    }

    /// Reloads without disturbing what the viewer is looking at.
    ///
    /// The loading state is only entered when there is nothing on screen yet; an already filled rail is
    /// updated in place, and an unchanged id set keeps its order so focus and scroll survive.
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
            let releases = try await client.latestReleases()
            guard !Task.isCancelled else { return }
            updatedAt = .now
            // The ids that are already on screen keep their order and only the elements are replaced, so a
            // refreshed episode count or rating lands on the card without moving focus. A genuinely
            // different list is taken as the service ordered it.
            let merged = RailContentMerge.merging(releases, into: current)
            state = merged.isEmpty ? .empty : .loaded(merged)
            Self.logger.info("Refreshed \(merged.count, privacy: .public) latest releases")
        } catch {
            guard !Task.isCancelled else { return }
            // A background refresh never replaces a working rail with an error screen: the viewer did
            // not ask for anything, so the old list simply stays.
            Self.logger
                .error("Latest refresh failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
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
            let releases = try await client.latestReleases()
            guard !Task.isCancelled else { return }
            updatedAt = .now
            state = releases.isEmpty ? .empty : .loaded(releases)
            Self.logger.info("Loaded \(releases.count, privacy: .public) latest releases")
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            Self.logger.error("Latest releases failed: \(String(describing: mapped), privacy: .public)")
            state = .failed(mapped)
        }
    }
}
