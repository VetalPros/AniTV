import Observation

/// How much traffic «Медиатека» produced, and how many times it decided to refresh.
///
/// The numbers exist for two readers: the log, where they tell a refresh that fetched six rails from one that
/// did nothing, and the hidden UI-test probe, which is the only way a test can prove that two appearances in a
/// row cost one refresh instead of two. Counting is a pair of integer increments, so production carries it
/// without a launch flag; only the probe element is test-only.
@MainActor
@Observable
final class LibraryMetrics {
    /// Requests the rails have issued since launch.
    private(set) var requests = 0
    /// Refresh cycles that really started something; a cycle that found every rail busy or unloaded does not
    /// count, because nothing was updated.
    private(set) var refreshes = 0

    /// Adds `count` requests to the total.
    func countRequests(_ count: Int = 1) {
        guard count > 0 else { return }
        requests += count
    }

    /// Records one refresh cycle.
    func countRefresh() {
        refreshes += 1
    }
}
