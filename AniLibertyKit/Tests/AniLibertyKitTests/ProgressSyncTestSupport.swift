@testable import AniLibertyKit
import Foundation

/// Clock that never waits: every sleep moves the virtual instant forward by the requested amount.
///
/// This is what makes the queue's ten-second window, rate limiter and retry pauses deterministic in
/// tests without spending real time.
final class ManualClock: ProgressSyncClock, @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date

    /// Creates a clock frozen at `start`.
    ///
    /// - Parameter start: Initial instant; fixed so tests do not depend on the wall clock.
    init(start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        instant = start
    }

    func now() -> Date {
        lock.withLock { instant }
    }

    func sleep(for duration: TimeInterval) async throws {
        try Task.checkCancellation()
        lock.withLock { instant = instant.addingTimeInterval(max(0, duration)) }
    }

    /// Moves the virtual instant forward without the queue's knowledge.
    ///
    /// - Parameter seconds: Seconds to add.
    func advance(by seconds: TimeInterval) {
        lock.withLock { instant = instant.addingTimeInterval(seconds) }
    }

    /// Current virtual instant.
    var current: Date {
        lock.withLock { instant }
    }
}

/// Scriptable ``ProgressSyncServer`` for tests: no network, every answer chosen by the test.
actor ProgressServerDouble: ProgressSyncServer {
    /// One scripted answer of a write request.
    enum Outcome: Sendable {
        /// `200` with an empty body.
        case accepted
        /// Any status, with the body and the optional `Retry-After` delay.
        case answered(status: Int, payload: Data, retryAfter: TimeInterval?)
        /// A transport failure, thrown instead of answering.
        case failed(ProgressSyncError)
        /// A request that never answers, so the queue's watchdog has to fire.
        case hang
    }

    private var outcomes: [Outcome]
    private var pages: [WatchHistoryStatus: WatchHistoryPage] = [:]
    private var historyError: ProgressSyncError?
    private var inFlight = 0

    private(set) var batches: [[WatchTimecodeUpdate]] = []
    private(set) var deleteBatches: [[UUID]] = []
    private(set) var peakInFlight = 0
    private(set) var historyRequests: [WatchHistoryStatus?] = []

    /// Creates a server double.
    ///
    /// - Parameter outcomes: Answers in order; once exhausted every write is accepted.
    init(outcomes: [Outcome] = [.accepted]) {
        self.outcomes = outcomes
    }

    /// Appends one scripted answer.
    ///
    /// - Parameter outcome: Answer to use after the already queued ones.
    func queue(_ outcome: Outcome) {
        outcomes.append(outcome)
    }

    /// Replaces the scripted answers.
    ///
    /// - Parameter outcomes: Answers in order.
    func setOutcomes(_ outcomes: [Outcome]) {
        self.outcomes = outcomes
    }

    /// Installs the answer of one history page.
    ///
    /// - Parameters:
    ///   - page: Page to answer with.
    ///   - status: Status filter the page belongs to.
    func setPage(_ page: WatchHistoryPage, for status: WatchHistoryStatus) {
        pages[status] = page
    }

    /// Makes the next history read fail.
    ///
    /// - Parameter error: Error to throw, or `nil` to answer normally again.
    func setHistoryError(_ error: ProgressSyncError?) {
        historyError = error
    }

    func updateWatchTimecodes(
        _ updates: [WatchTimecodeUpdate],
        token _: String?
    ) async throws -> ProgressMutation {
        batches.append(updates)
        return try await answer()
    }

    func deleteTimecodes(
        episodeIDs: [UUID],
        token _: String?
    ) async throws -> ProgressMutation {
        deleteBatches.append(episodeIDs)
        return try await answer()
    }

    /// Counts one in-flight request and answers with the next scripted outcome.
    private func answer() async throws -> ProgressMutation {
        inFlight += 1
        peakInFlight = max(peakInFlight, inFlight)
        defer { inFlight -= 1 }

        let outcome = outcomes.isEmpty ? .accepted : outcomes.removeFirst()
        switch outcome {
        case .accepted:
            return ProgressMutation(status: 200, payload: Data())
        case let .answered(status, payload, retryAfter):
            return ProgressMutation(status: status, payload: payload, retryAfter: retryAfter)
        case let .failed(error):
            throw error
        case .hang:
            try await Task.sleep(for: .seconds(600))
            return ProgressMutation(status: 200, payload: Data())
        }
    }

    func watchHistory(
        token _: String?,
        period _: WatchHistoryPeriod?,
        status: WatchHistoryStatus?,
        page _: Int,
        limit _: Int
    ) async throws -> ProgressAnswer<WatchHistoryPage> {
        historyRequests.append(status)
        if let historyError {
            throw historyError
        }
        let value = status.flatMap { pages[$0] } ?? WatchHistoryPage(
            entries: [],
            counts: nil,
            total: 0,
            currentPage: 1,
            totalPages: 1
        )
        return ProgressAnswer(status: 200, value: value, payload: Data())
    }
}
