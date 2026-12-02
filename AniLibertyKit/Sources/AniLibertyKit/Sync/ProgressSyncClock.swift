import Foundation

/// Time source of the sync layer.
///
/// The queue sleeps between writes (the ten-second per-episode window, retry pauses, the rate
/// limiter), so its tests need a clock that advances without waiting for real time. The production
/// implementation is ``SystemProgressSyncClock``; a test injects a manual one instead.
public protocol ProgressSyncClock: Sendable {
    /// Current instant.
    ///
    /// - Returns: The clock's notion of "now".
    func now() -> Date

    /// Suspends the caller for `duration`.
    ///
    /// - Parameter duration: Seconds to wait; a negative value is treated as zero.
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    func sleep(for duration: TimeInterval) async throws
}

/// Wall-clock ``ProgressSyncClock`` backed by `Date` and `Task.sleep`.
public struct SystemProgressSyncClock: ProgressSyncClock {
    /// Creates the system clock.
    public init() {}

    /// Current instant, straight from `Date`.
    ///
    /// - Returns: `Date()`.
    public func now() -> Date {
        Date()
    }

    /// Suspends the caller with `Task.sleep`.
    ///
    /// - Parameter duration: Seconds to wait.
    /// - Throws: `CancellationError` when the task is cancelled during the wait.
    public func sleep(for duration: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(max(0, duration)))
    }
}
