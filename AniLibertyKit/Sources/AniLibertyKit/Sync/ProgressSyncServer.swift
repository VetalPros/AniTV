import Foundation

/// The two progress calls the sync layer makes, behind one injectable seam.
///
/// ``AniLibertyClient`` already implements both signatures, so the app passes the shared client and
/// the tests pass a double; nothing in the sync layer talks to `URLSession`.
public protocol ProgressSyncServer: Sendable {
    /// Sends progress records to the account.
    ///
    /// The answer is returned, not judged: `200` means "accepted", `403` means "not signed in",
    /// `422` means "one element is permanently invalid" and `429` means "too many writes". Transport
    /// failures and timeouts throw.
    ///
    /// - Parameters:
    ///   - updates: Records to store, at most 50 per call from the queue.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The raw answer with its status and, for `429`, the retry delay.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    func updateWatchTimecodes(
        _ updates: [WatchTimecodeUpdate],
        token: String?
    ) async throws -> ProgressMutation

    /// Fetches one page of the account's viewing history.
    ///
    /// - Parameters:
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    ///   - period: Period filter in the service's UTC calendar; `nil` means no filter.
    ///   - status: `unwatched` or `watched`; `nil` means both.
    ///   - page: One-based page number.
    ///   - limit: Page size.
    /// - Returns: The page with its counters.
    /// - Throws: `AniLibertyError` when the request fails or answers non-2xx.
    func watchHistory(
        token: String?,
        period: WatchHistoryPeriod?,
        status: WatchHistoryStatus?,
        page: Int,
        limit: Int
    ) async throws -> ProgressAnswer<WatchHistoryPage>
}

/// The production client is the sync layer's server.
///
/// Both requirements are already actor-isolated and asynchronous, so the conformance is empty.
extension AniLibertyClient: ProgressSyncServer {}
