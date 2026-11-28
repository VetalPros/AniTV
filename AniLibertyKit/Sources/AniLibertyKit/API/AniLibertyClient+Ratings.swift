import Foundation

/// Rating endpoints: the authenticated user's own score for one release.
///
/// The token always arrives as a parameter, like every other account call. The requests use
/// the same clean session as favourites, so the service's cookie jar and cache cannot leak
/// between calls, and 401/403 surface as ``AniLibertyError/httpStatus(_:)`` — the signal the
/// screens use to ask the user to sign in again.
public extension AniLibertyClient {
    /// Fetches the user's own score for a release.
    ///
    /// `GET /anime/releases/{releaseId}/rating` answers
    /// `{"release_id": 9000, "score": 7 | null}`; a `null` score means «not rated yet».
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - token: Session token.
    /// - Returns: The rating with its score, or a `nil` score when there is none.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func releaseRating(releaseID: Int, token: String) async throws -> ReleaseRating {
        try await performRating(releaseID: releaseID, method: "GET", body: nil, token: token)
    }

    /// Sets or replaces the user's score for a release.
    ///
    /// `POST /anime/releases/{releaseId}/rating` takes `{"score": 1…10}` and answers with
    /// the stored rating. The score is clamped into `1...10` so a stray slider value cannot
    /// produce the 422 the service would answer.
    ///
    /// - Parameters:
    ///   - score: Score in `1...10`; values outside the range are clamped.
    ///   - releaseID: Numeric identifier of the release.
    ///   - token: Session token.
    /// - Returns: The stored rating.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func rateRelease(_ score: Int, releaseID: Int, token: String) async throws -> ReleaseRating {
        let clamped = min(max(score, 1), 10)
        let body = try Self.encode(RatingBody(score: clamped))
        return try await performRating(
            releaseID: releaseID,
            method: "POST",
            body: body,
            token: token,
            emptyAnswer: ReleaseRating(releaseID: releaseID, score: clamped)
        )
    }

    /// Removes the user's score from a release.
    ///
    /// `DELETE /anime/releases/{releaseId}/rating` answers with the same object, whose
    /// `score` is now `null`. Removing a score that was never given is not an error.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - token: Session token.
    /// - Returns: The rating after the removal, always with a `nil` score.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func removeRating(releaseID: Int, token: String) async throws -> ReleaseRating {
        try await performRating(
            releaseID: releaseID,
            method: "DELETE",
            body: nil,
            token: token,
            emptyAnswer: ReleaseRating(releaseID: releaseID, score: nil)
        )
    }

    /// Sends one rating request and decodes the stored rating.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release.
    ///   - method: HTTP method of the mutation, or `GET`.
    ///   - body: Encoded body, `nil` for `GET` and `DELETE`.
    ///   - token: Session token.
    ///   - emptyAnswer: What a bodyless 2xx answer means; only mutations pass one.
    /// - Returns: The decoded rating.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    private func performRating(
        releaseID: Int,
        method: String,
        body: Data?,
        token: String,
        emptyAnswer: ReleaseRating? = nil
    ) async throws -> ReleaseRating {
        let request = try makeRequest(
            path: "\(ServiceURL.apiPrefix)/anime/releases/\(releaseID)/rating",
            method: method,
            body: body,
            token: token
        )
        let (data, status) = try await perform(request, over: accountTransport)
        guard (200 ..< 300).contains(status) else {
            throw AniLibertyError.httpStatus(status)
        }
        if data.isEmpty, let emptyAnswer {
            return emptyAnswer
        }
        return try decode(ReleaseRating.self, from: data)
    }
}

/// Body of the rating `POST`: `{"score": 1…10}`.
private struct RatingBody: Encodable {
    let score: Int
}
