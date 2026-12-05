import Foundation

/// The progress calls the sync layer makes, behind one injectable seam.
///
/// ``AniLibertyClient`` already implements the write and history signatures, so the app passes the
/// shared client and the tests pass a double; nothing in the sync layer talks to `URLSession`.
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

    /// Forgets the stored progress of episodes on the account.
    ///
    /// The service removes a record — including the `is_watched` mark — only through
    /// `DELETE /accounts/users/me/views/timecodes`, which takes the identifiers in the body.
    /// The answer is read the same way as a write: `200` accepted, `403` not signed in, `422` one
    /// element is permanently invalid, `429` too many requests.
    ///
    /// - Parameters:
    ///   - episodeIDs: Episodes whose progress should disappear, at most 50 per call from the queue.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The raw answer with its status and, for `429`, the retry delay.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    func deleteTimecodes(episodeIDs: [UUID], token: String?) async throws -> ProgressMutation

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
/// The write and history requirements are already actor-isolated methods of the client; the deletion
/// is added below, on top of the client's own `DELETE` with a body.
extension AniLibertyClient: ProgressSyncServer {}

public extension ProgressSyncServer {
    /// Default implementation for server doubles that do not model deletions.
    ///
    /// It answers as an accepted no-op, so a double written before the queue learned to unmark an
    /// episode keeps compiling and lets the queue drain — the UI-test double already accepts every
    /// mutation without touching the network. ``AniLibertyClient`` overrides this with the real
    /// request; a double that has to observe deletions must implement it too.
    ///
    /// - Parameters:
    ///   - episodeIDs: Episodes the caller wanted forgotten.
    ///   - token: Session token, unused here.
    /// - Returns: An accepted answer without a body.
    func deleteTimecodes(episodeIDs _: [UUID], token _: String?) async throws -> ProgressMutation {
        ProgressMutation(status: 200, payload: Data())
    }
}

public extension AniLibertyClient {
    /// Forgets progress on the account for the given episodes.
    ///
    /// The typed identifiers become the strings the wire type wants, so callers keep working with
    /// `UUID`s from the release payload. The kit's own `DELETE` with a body already sets
    /// `Content-Type`, which the service requires for that request.
    ///
    /// - Parameters:
    ///   - episodeIDs: Episodes whose record should disappear.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The raw answer, with the status the sync queue interprets.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    func deleteTimecodes(episodeIDs: [UUID], token: String?) async throws -> ProgressMutation {
        try await deleteWatchTimecodes(episodeIDs.map { $0.uuidString.lowercased() }, token: token)
    }
}
