import Foundation

/// Collection endpoints: placing the user's release into one of the five collections.
///
/// The token always arrives as a parameter, and the calls follow the favourites pattern:
/// the same clean session, the same `Bearer` header and the same
/// ``AniLibertyError/httpStatus(_:)`` mapping for 401/403.
public extension AniLibertyClient {
    /// Fetches one page of the releases in one of the user's collections.
    ///
    /// `GET /accounts/users/me/collections/releases` returns the same
    /// `data`/`meta.pagination` envelope as the catalogue and the favourites list — each
    /// element is a ``Release`` with its genres and episodes — so ``CatalogPage`` is reused
    /// and the pagination needs no second decoder. `type_of_collection` is **required** by
    /// the schema and must be one of the five ``CollectionType`` raw values.
    ///
    /// `page` and `limit` are clamped like the catalogue's: the service rejects a page size
    /// above ``CatalogPage/maximumLimit`` with HTTP 422, and a screen must not fail because
    /// a slider went too far. No retry is attempted; an expired session answers
    /// ``AniLibertyError/httpStatus(_:)`` with 401/403 exactly like the favourites calls.
    ///
    /// - Parameters:
    ///   - collection: Collection to list.
    ///   - token: Session token.
    ///   - page: One-based page number; values below 1 become 1.
    ///   - limit: Page size; clamped into `1...CatalogPage.maximumLimit`.
    /// - Returns: The releases of this page with their pagination.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func collectionReleases(
        _ collection: CollectionType,
        token: String,
        page: Int = 1,
        limit: Int = CatalogPage.defaultLimit
    ) async throws -> CatalogPage {
        let safePage = max(1, page)
        let safeLimit = min(max(1, limit), CatalogPage.maximumLimit)
        let request = try makeRequest(
            path: "\(ServiceURL.apiPrefix)/accounts/users/me/collections/releases",
            method: "GET",
            query: [
                URLQueryItem(name: "type_of_collection", value: collection.rawValue),
                URLQueryItem(name: "page", value: String(safePage)),
                URLQueryItem(name: "limit", value: String(safeLimit)),
            ],
            token: token
        )
        let (data, status) = try await perform(request, over: accountTransport)
        guard (200 ..< 300).contains(status) else {
            throw AniLibertyError.httpStatus(status)
        }
        return try decode(CatalogPage.self, from: data)
    }

    /// Fetches every release the user has placed into a collection.
    ///
    /// `GET /accounts/users/me/collections/ids` answers the same positional pairs as the
    /// mutations: `[[10272, "WATCHING"], [10359, "PLANNED"], …]`. This is the cheap call a
    /// release screen makes on open to show the current status, without paging whole
    /// collection lists.
    ///
    /// - Parameter token: Session token.
    /// - Returns: One membership per release, in the order the service sends them.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func collectionMemberships(token: String) async throws -> [CollectionMembership] {
        let request = try makeRequest(
            path: "\(ServiceURL.apiPrefix)/accounts/users/me/collections/ids",
            method: "GET",
            token: token
        )
        let (data, status) = try await perform(request, over: accountTransport)
        guard (200 ..< 300).contains(status) else {
            throw AniLibertyError.httpStatus(status)
        }
        return try decode([CollectionMembership].self, from: data)
    }

    /// Finds the collection one release is currently in.
    ///
    /// A thin filter over ``collectionMemberships(token:)``, so a screen that shows one
    /// release does not have to hold the whole list. The first match wins, mirroring the
    /// order of the service's answer.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - token: Session token.
    /// - Returns: The collection the release is in, or `nil` when it is in none.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func collectionMembership(for releaseID: Int, token: String) async throws -> CollectionType? {
        try await collectionMemberships(token: token)
            .first { $0.releaseID == releaseID }?
            .collection
    }

    /// Adds a release to a collection, or moves it there.
    ///
    /// `POST /accounts/users/me/collections` takes an **array** of
    /// `{"release_id": …, "type_of_collection": …}` objects — even for a single release —
    /// and answers with the resulting `[release_id, type]` pairs, so the screen can refresh
    /// its state without a second call.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - collection: Target collection.
    ///   - token: Session token.
    /// - Returns: Membership pairs after the change; empty when the service answers no body.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func addToCollection(
        _ releaseID: Int,
        collection: CollectionType,
        token: String
    ) async throws -> [CollectionMembership] {
        let body = try Self.encode([CollectionBody(releaseID: releaseID, collection: collection)])
        return try await performCollectionMutation(method: "POST", body: body, token: token)
    }

    /// Removes a release from the user's collections.
    ///
    /// `DELETE /accounts/users/me/collections` takes `[{"release_id": …}]`. The collection
    /// type is not part of the body, so the release leaves every collection it was in.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - token: Session token.
    /// - Returns: Remaining membership pairs; empty when the service answers no body.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func removeFromCollections(_ releaseID: Int, token: String) async throws -> [CollectionMembership] {
        let body = try Self.encode([CollectionRemovalBody(releaseID: releaseID)])
        return try await performCollectionMutation(method: "DELETE", body: body, token: token)
    }

    /// Sends one collections mutation and decodes the resulting membership pairs.
    ///
    /// - Parameters:
    ///   - method: `POST` or `DELETE`.
    ///   - body: Encoded request body.
    ///   - token: Session token.
    /// - Returns: Membership pairs after the change, or `[]` for a bodyless 2xx answer.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    private func performCollectionMutation(
        method: String,
        body: Data,
        token: String
    ) async throws -> [CollectionMembership] {
        let request = try makeRequest(
            path: "\(ServiceURL.apiPrefix)/accounts/users/me/collections",
            method: method,
            body: body,
            token: token
        )
        let (data, status) = try await perform(request, over: accountTransport)
        guard (200 ..< 300).contains(status) else {
            throw AniLibertyError.httpStatus(status)
        }
        // A `204 No Content` is not what the schema promises, but a successful mutation must
        // never turn into a decoding failure on screen.
        guard !data.isEmpty else {
            return []
        }
        return try decode([CollectionMembership].self, from: data)
    }
}

/// Body element of the collections `POST`: `{"release_id": …, "type_of_collection": …}`.
private struct CollectionBody: Encodable {
    let releaseID: Int
    let collection: CollectionType

    private enum CodingKeys: String, CodingKey {
        case releaseID = "release_id"
        case collection = "type_of_collection"
    }
}

/// Body element of the collections `DELETE`: `{"release_id": …}`.
private struct CollectionRemovalBody: Encodable {
    let releaseID: Int

    private enum CodingKeys: String, CodingKey {
        case releaseID = "release_id"
    }
}
