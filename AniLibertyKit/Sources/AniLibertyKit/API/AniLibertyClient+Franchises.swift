import Foundation

/// Franchise endpoints: which parts a series has and what they are.
///
/// Both calls go through the same transport as every other public request: the shared `User-Agent`,
/// the 30 s timeout and the session's `URLCache`. The service answers `cache-control: no-cache, private`
/// with no `ETag` (measured 2026-12-01), so a conditional request would save nothing; the release screen
/// fetches a franchise once when it appears instead of polling it, which is the same politeness rule the
/// schedule and the detail screen follow.
public extension AniLibertyClient {
    /// Fetches the franchises one release belongs to.
    ///
    /// `GET /api/v1/anime/franchises/release/{releaseId}` answers a **bare array**, and usually an
    /// empty one: most releases are not part of a franchise. A non-empty answer carries the whole
    /// franchise with every part embedded, so the rail needs no follow-up request.
    ///
    /// - Parameter releaseID: Numeric identifier of the release.
    /// - Returns: Franchises in the order the service sends them; empty when the release has none.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func franchise(forRelease releaseID: Int) async throws -> [Franchise] {
        try await fetch(
            path: "\(ServiceURL.apiPrefix)/anime/franchises/release/\(releaseID)",
            method: "GET",
            as: [Franchise].self
        )
    }

    /// Fetches one franchise by its identifier.
    ///
    /// `GET /api/v1/anime/franchises/{franchiseId}` answers the same object the release lookup embeds,
    /// including `franchise_releases` with a full ``Release`` per part.
    ///
    /// - Parameter id: Franchise identifier (a UUID string on the wire).
    /// - Returns: The franchise with its parts ordered by `sort_order`.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func franchise(id: String) async throws -> Franchise {
        try await fetch(
            path: "\(ServiceURL.apiPrefix)/anime/franchises/\(id)",
            method: "GET",
            as: Franchise.self
        )
    }
}
