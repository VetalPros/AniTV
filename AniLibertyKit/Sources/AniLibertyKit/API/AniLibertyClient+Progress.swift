import Foundation

/// Progress endpoints: where the viewer stopped, stored on the account instead of on this device.
///
/// The service keys everything by `release_episode_id` — the UUID the release detail payload carries
/// as `Episode.id` — so a local ``PlaybackProgress`` can be sent as-is once its episode identifier is
/// written out as a string.
///
/// Writes and deletes take an array (up to 1000 elements) and answer `200` with an undocumented body,
/// which is why they return ``ProgressMutation`` rather than a decoded value: the sync layer has to be
/// able to read a `422` or a `429` answer instead of receiving a thrown status. Reads return
/// ``ProgressAnswer``, which keeps the status next to the decoded value.
///
/// Every call takes the token as a parameter and `nil` means "send no `Authorization` header at all",
/// which is what the service rejects with `403` — a diagnostic run uses that to record the refusal.
public extension AniLibertyClient {
    /// Fetches every stored progress record of the account.
    ///
    /// `GET /api/v1/accounts/users/me/views/timecodes` answers an array of positional triples
    /// `["<episode uuid>", time, is_watched]` — see ``WatchTimecode``.
    ///
    /// - Parameters:
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    ///   - since: When given, only records updated after this instant are returned (`since`).
    /// - Returns: The records in the order the service sent them.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func watchTimecodes(token: String?, since: Date? = nil) async throws -> ProgressAnswer<[WatchTimecode]> {
        var query: [URLQueryItem] = []
        if let since {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            query.append(URLQueryItem(name: "since", value: formatter.string(from: since)))
        }
        return try await progressRead(path: Self.timecodesPath, query: query, token: token)
    }

    /// Sends progress records to the account.
    ///
    /// `POST /api/v1/accounts/users/me/views/timecodes` takes the array documented by
    /// ``WatchTimecodeUpdate`` and answers `200`. Two service rules matter to a caller: repeated
    /// saves of one episode closer together than ten seconds are skipped silently unless the episode
    /// became watched or the position moved backwards, and more than 120 writes a minute answer `429`.
    ///
    /// - Parameters:
    ///   - updates: Records to store; duplicated episode identifiers collapse to the last one.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The raw answer, with the status the caller must interpret.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    func updateWatchTimecodes(
        _ updates: [WatchTimecodeUpdate],
        token: String?
    ) async throws -> ProgressMutation {
        let body = try Self.encode(updates)
        return try await progressMutation(path: Self.timecodesPath, method: "POST", body: body, token: token)
    }

    /// Forgets stored progress of the given episodes.
    ///
    /// `DELETE /api/v1/accounts/users/me/views/timecodes` takes `[{"release_episode_id": …}]` and
    /// answers `200`. A `DELETE` with a body is unusual but legal, so the identifiers travel there
    /// rather than in a query string.
    ///
    /// - Parameters:
    ///   - releaseEpisodeIDs: Episode identifiers whose progress should disappear.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The raw answer, with the status the caller must interpret.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    func deleteWatchTimecodes(
        _ releaseEpisodeIDs: [String],
        token: String?
    ) async throws -> ProgressMutation {
        let body = try Self.encode(releaseEpisodeIDs.map(TimecodeDeletion.init))
        return try await progressMutation(path: Self.timecodesPath, method: "DELETE", body: body, token: token)
    }

    /// Fetches one page of the account's viewing history.
    ///
    /// `GET /api/v1/accounts/users/me/views/history` answers the `data`/`meta` envelope decoded by
    /// ``WatchHistoryPage``: each entry is the progress row with its episode and release embedded,
    /// and `meta.counts` carries the counters the history chips show.
    ///
    /// - Parameters:
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    ///   - period: Period filter in the service's UTC calendar; `nil` means no period filter.
    ///   - status: `unwatched` or `watched`; `nil` means both.
    ///   - page: One-based page number; values below 1 become 1.
    ///   - limit: Page size; clamped into `1...WatchHistoryPage.maximumLimit`.
    /// - Returns: The page with its counters.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func watchHistory(
        token: String?,
        period: WatchHistoryPeriod? = nil,
        status: WatchHistoryStatus? = nil,
        page: Int = 1,
        limit: Int = WatchHistoryPage.defaultLimit
    ) async throws -> ProgressAnswer<WatchHistoryPage> {
        var query = [
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "limit", value: String(min(max(1, limit), WatchHistoryPage.maximumLimit))),
        ]
        if let period {
            query.append(URLQueryItem(name: "f[period]", value: period.rawValue))
        }
        if let status {
            query.append(URLQueryItem(name: "f[status]", value: status.rawValue))
        }
        return try await progressRead(
            path: "\(ServiceURL.apiPrefix)/accounts/users/me/views/history",
            query: query,
            token: token
        )
    }

    /// Fetches the account's progress for every episode of one release.
    ///
    /// `GET /api/v1/anime/releases/{idOrAlias}/episodes/timecodes` answers an array of
    /// ``EpisodeWatchView`` — the same rows as the history, without the embedded episode. The service
    /// caches this answer for one to two minutes, so it is not a live signal.
    ///
    /// - Parameters:
    ///   - idOrAlias: Numeric identifier or slug of the release.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: One row per episode that has progress.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func releaseWatchViews(
        idOrAlias: String,
        token: String?
    ) async throws -> ProgressAnswer<[EpisodeWatchView]> {
        let path = "\(ServiceURL.apiPrefix)/anime/releases/\(idOrAlias)/episodes/timecodes"
        return try await progressRead(path: path, token: token)
    }

    /// Fetches the account's progress for one episode.
    ///
    /// `GET /api/v1/anime/releases/episodes/{releaseEpisodeId}/timecode` answers one
    /// ``EpisodeWatchView``; an episode that was never played answers `404`. Like the release-wide
    /// call, the answer is cached for one to two minutes.
    ///
    /// - Parameters:
    ///   - releaseEpisodeID: Identifier of the release episode.
    ///   - token: Session token, or `nil` to send the request unauthenticated.
    /// - Returns: The stored progress of that episode.
    /// - Throws: `AniLibertyError`, including `.httpStatus(404)` when there is no record.
    func episodeWatchView(
        releaseEpisodeID: String,
        token: String?
    ) async throws -> ProgressAnswer<EpisodeWatchView> {
        let path = "\(ServiceURL.apiPrefix)/anime/releases/episodes/\(releaseEpisodeID)/timecode"
        return try await progressRead(path: path, token: token)
    }

    /// Path shared by the three account-level timecode calls.
    private static var timecodesPath: String {
        "\(ServiceURL.apiPrefix)/accounts/users/me/views/timecodes"
    }

    /// Performs one authenticated read and decodes a 2xx answer.
    ///
    /// - Parameters:
    ///   - path: Endpoint path below the configured base URL.
    ///   - query: Query items, in the order they should be sent.
    ///   - token: Session token, or `nil` for an unauthenticated request.
    /// - Returns: The status and the decoded value.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    private func progressRead<T: Decodable & Sendable & Equatable>(
        path: String,
        query: [URLQueryItem] = [],
        token: String?
    ) async throws -> ProgressAnswer<T> {
        let request = try makeRequest(path: path, method: "GET", query: query, token: token)
        let answer = try await progressExchange(request)
        guard (200 ..< 300).contains(answer.status) else {
            throw AniLibertyError.httpStatus(answer.status)
        }
        return try ProgressAnswer(
            status: answer.status,
            value: decode(T.self, from: answer.data),
            payload: answer.data
        )
    }

    /// Sends one progress request with a watchdog.
    ///
    /// The tvOS simulator occasionally leaves a request in flight forever — no answer, no error, and the
    /// request's own timeout does not fire (the same failure ``withTimeout`` exists for on the profile call).
    /// A sync layer that hits it must fail visibly instead of waiting forever, so every progress request is
    /// abandoned after 20 seconds.
    ///
    /// - Parameter request: Fully built request.
    /// - Returns: The body, the HTTP status and the delay a `429` asked for.
    /// - Throws: `AniLibertyError` when the request fails or does not answer in time.
    private func progressExchange(_ request: URLRequest) async throws -> ProgressHTTPAnswer {
        let answer = try await withTimeout(seconds: 20) { [self] in
            try await performDetailed(request, over: accountTransport)
        }
        return ProgressHTTPAnswer(
            data: answer.data,
            status: answer.response.statusCode,
            retryAfter: Self.retryAfter(from: answer.response)
        )
    }

    /// Parses a `Retry-After` header into a delay in seconds.
    ///
    /// The header may be either a number of seconds or an HTTP date; both forms are accepted, and
    /// anything else (or a past date) is reported as "no advice".
    ///
    /// - Parameter response: Response whose headers are read.
    /// - Returns: Seconds to wait, or `nil`.
    private static func retryAfter(from response: HTTPURLResponse) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else {
            return nil
        }
        if let seconds = TimeInterval(raw) {
            return max(0, seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else {
            return nil
        }
        return max(0, date.timeIntervalSinceNow)
    }

    /// Performs one authenticated mutation and keeps its status and body.
    ///
    /// - Parameters:
    ///   - path: Endpoint path below the configured base URL.
    ///   - method: HTTP method of the mutation.
    ///   - body: Encoded JSON body.
    ///   - token: Session token, or `nil` for an unauthenticated request.
    /// - Returns: The raw answer, whatever its status.
    /// - Throws: `AniLibertyError` when the request could not be built or sent.
    private func progressMutation(
        path: String,
        method: String,
        body: Data,
        token: String?
    ) async throws -> ProgressMutation {
        let request = try makeRequest(path: path, method: method, body: body, token: token)
        let answer = try await progressExchange(request)
        return ProgressMutation(
            status: answer.status,
            payload: answer.data,
            retryAfter: answer.retryAfter
        )
    }
}

/// Body element of `DELETE /accounts/users/me/views/timecodes`: `{"release_episode_id": …}`.
private struct TimecodeDeletion: Encodable {
    let releaseEpisodeID: String

    private enum CodingKeys: String, CodingKey {
        case releaseEpisodeID = "release_episode_id"
    }
}
