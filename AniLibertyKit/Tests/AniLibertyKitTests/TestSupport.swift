@testable import AniLibertyKit
import Foundation
import Testing

/// Loads the captured API payloads that live in `Fixtures/`.
///
/// The fixtures are the only source of realistic JSON in the test suite: everything else is
/// hand-written for edge cases. They are read through the test bundle so the tests can run
/// from any working directory.
enum Fixtures {
    /// Failure modes of the fixture loader.
    enum FixturesError: Error {
        /// The requested fixture is not part of the test bundle.
        case missing(String)
    }

    /// Reads one fixture from the bundle.
    ///
    /// - Parameter name: File name without the `.json` extension.
    /// - Returns: Raw bytes of the fixture.
    /// - Throws: `FixturesError.missing` when the bundle does not contain the file.
    static func data(named name: String) throws -> Data {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: "json",
            subdirectory: "Fixtures"
        ) else {
            throw FixturesError.missing(name)
        }
        return try Data(contentsOf: url)
    }

    /// The latest-releases feed: a bare array of three releases without episodes.
    static func latestReleases() throws -> Data {
        try data(named: "releases_latest")
    }

    /// One release with its episode list and timecodes.
    static func releaseDetail() throws -> Data {
        try data(named: "release_detail")
    }

    /// Trimmed answer of `GET /anime/schedule/now`: one entry per bucket, with one published
    /// episode, one entry for an upcoming day and one finished season.
    static func scheduleNow() throws -> Data {
        try data(named: "schedule_now")
    }

    /// Trimmed answer of `GET /anime/schedule/week`: a bare array with **one entry per
    /// weekday**, including a finished season whose next episode number is `null`.
    static func scheduleWeek() throws -> Data {
        try data(named: "schedule_week")
    }

    /// Trimmed fragment of the latest-releases feed carrying the 2026-11 metadata fields:
    /// external ratings, publish day, production flag, duration, comment count, distribution.
    static func releaseMetadata() throws -> Data {
        try data(named: "release_metadata")
    }

    /// **Synthesized** answer of `GET /accounts/users/me/collections/ids` — the positional
    /// `[release_id, type]` pairs, built from the OpenAPI schema.
    static func collectionMemberships() throws -> Data {
        try data(named: "collection_memberships")
    }

    /// One page of the unfiltered catalogue, three releases with their pagination.
    static func catalogPage() throws -> Data {
        try data(named: "catalog_page")
    }

    /// One page of the catalogue filtered by `f.search = "маска"`.
    static func catalogSearch() throws -> Data {
        try data(named: "catalog_search")
    }

    /// Reference payload of the catalogue endpoint, called `genres`, `types`, `seasons`,
    /// `sorting` or `years`.
    static func reference(_ name: String) throws -> Data {
        try data(named: "reference_\(name)")
    }

    /// Live response of `POST /accounts/otp/get`; carries a real but expired code.
    static func otpGet() throws -> Data {
        try data(named: "otp_get")
    }

    /// Recorded body of the HTTP 500 answer `POST /accounts/otp/login` gives while a code
    /// is still waiting for confirmation.
    static func otpLoginPending() throws -> Data {
        try data(named: "otp_login_pending")
    }

    /// **Synthesized** profile payload built from the OpenAPI schema — never recorded,
    /// because no account is available to record it from.
    static func userProfile() throws -> Data {
        try data(named: "user_profile")
    }

    /// **Synthesized** favourites page built from the OpenAPI schema — never recorded,
    /// because no account is available to record it from.
    static func favoritesReleases() throws -> Data {
        try data(named: "favorites_releases")
    }

    /// **Synthesized** empty favourites page: `data: []` with a zero-total pagination,
    /// built from the OpenAPI envelope schema.
    static func favoritesReleasesEmpty() throws -> Data {
        try data(named: "favorites_releases_empty")
    }

    /// **Synthesized** one-page answer of
    /// `GET /accounts/users/me/collections/releases?type_of_collection=…`, built from the
    /// OpenAPI schema — never recorded, because no account is available.
    static func collectionReleases() throws -> Data {
        try data(named: "collection_releases")
    }

    /// **Synthesized** empty collection page: `data: []` with a zero-total pagination.
    static func collectionReleasesEmpty() throws -> Data {
        try data(named: "collection_releases_empty")
    }

    /// Recorded answer of `GET /anime/franchises/release/9660`, trimmed to three of the eight
    /// parts (sort orders 1, 5 and 7); every kept field is verbatim.
    static func franchisesForRelease() throws -> Data {
        try data(named: "franchises_for_release")
    }

    /// Recorded answer of `GET /anime/franchises/release/10339`: a bare empty array, which is
    /// the usual answer for a release that is not part of a franchise.
    static func franchisesEmpty() throws -> Data {
        try data(named: "franchises_empty")
    }

    /// Answer of `GET /accounts/users/me/views/timecodes`, built from the live run of 2026-12-02.
    ///
    /// The endpoint answers positional `[uuid, time, is_watched]` triples; the first element carries the
    /// exact values the service returned for the spike's record (`123`, `false`), the second exercises the
    /// fractional-time and watched shape from the same schema. The raw body was not archived, only decoded.
    static func watchTimecodes() throws -> Data {
        try data(named: "views_timecodes")
    }

    /// Answer of `GET /accounts/users/me/views/history?f[status]=unwatched&limit=20`, recorded live on
    /// 2026-12-02 and trimmed to the fields the history model reads: the entry fields are verbatim, while
    /// `user_id`, the HLS links and the picture block were removed — they are personal data and the test
    /// account's stream links, which this public repository has no use for.
    static func watchHistoryPage() throws -> Data {
        try data(named: "views_history_page")
    }

    /// Answer of `GET /anime/releases/episodes/{id}/timecode`, recorded live on 2026-12-02 with
    /// `user_id` removed.
    static func episodeTimecode() throws -> Data {
        try data(named: "episode_timecode")
    }
}

/// In-memory ``AuthTokenStoring`` for tests and previews.
actor InMemoryTokenStore: AuthTokenStoring {
    private var token: String?

    /// Creates a store, optionally already holding a token.
    ///
    /// - Parameter token: Initial token value.
    init(token: String? = nil) {
        self.token = token
    }

    func load() async throws -> String? {
        token
    }

    func save(_ token: String) async throws {
        self.token = token
    }

    func delete() async throws {
        token = nil
    }
}

/// Transport double that records every request and answers with a fixed handler.
///
/// Being an `actor` keeps the recordings safe under the parallel test runner, and the
/// `HTTPTransport` conformance keeps the production injection seam honest.
actor StubTransport: HTTPTransport {
    /// The parts of a request the tests care about.
    struct RecordedRequest: Sendable {
        /// Absolute URL of the request.
        let url: URL?
        /// HTTP method, usually `GET`.
        let method: String?
        /// `Accept` header value.
        let accept: String?
        /// `User-Agent` header value.
        let userAgent: String?
        /// `Content-Type` header value, set on requests that carry a body.
        let contentType: String?
        /// `Authorization` header value; carries the bearer token on authenticated calls.
        let authorization: String?
        /// Raw body of the request, when it has one.
        let body: Data?
        /// Per-request timeout in seconds.
        let timeout: TimeInterval
    }

    /// Failure modes of the stub itself, never of the code under test.
    enum StubError: Error {
        /// The request had no URL to answer for.
        case missingURL
        /// `HTTPURLResponse` could not be built for the request.
        case responseCreationFailed
    }

    /// Requests that reached the stub, in arrival order.
    private(set) var recorded: [RecordedRequest] = []
    private let handler: @Sendable (URLRequest) throws -> (Data, URLResponse)

    /// Creates a stub with a custom handler.
    ///
    /// - Parameter handler: Produces the response for a request, or throws to simulate a
    ///   transport-level failure.
    init(handler: @escaping @Sendable (URLRequest) throws -> (Data, URLResponse)) {
        self.handler = handler
    }

    /// Creates a stub that always answers with the same payload and status.
    ///
    /// - Parameters:
    ///   - data: Body to return.
    ///   - status: HTTP status code, `200` by default.
    /// - Returns: A ready-to-inject transport.
    static func serving(_ data: Data, status: Int = 200) -> StubTransport {
        StubTransport { request in
            try (data, Self.response(for: request, status: status))
        }
    }

    /// Creates a stub that always fails at the transport level.
    ///
    /// - Parameter error: The error to throw for every request.
    /// - Returns: A ready-to-inject transport.
    static func failing(with error: any Error) -> StubTransport {
        StubTransport { _ in throw error }
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        recorded.append(
            RecordedRequest(
                url: request.url,
                method: request.httpMethod,
                accept: request.value(forHTTPHeaderField: "Accept"),
                userAgent: request.value(forHTTPHeaderField: "User-Agent"),
                contentType: request.value(forHTTPHeaderField: "Content-Type"),
                authorization: request.value(forHTTPHeaderField: "Authorization"),
                body: request.httpBody,
                timeout: request.timeoutInterval
            )
        )
        return try handler(request)
    }

    /// Number of requests the stub has seen.
    func requestCount() -> Int {
        recorded.count
    }

    /// Builds an `HTTPURLResponse` for a request.
    ///
    /// - Parameters:
    ///   - request: Request being answered.
    ///   - status: HTTP status code to report.
    /// - Returns: A response carrying the request URL.
    /// - Throws: `StubError` when the request has no URL or the response cannot be built.
    static func response(for request: URLRequest, status: Int) throws -> HTTPURLResponse {
        guard let url = request.url else {
            throw StubError.missingURL
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else {
            throw StubError.responseCreationFailed
        }
        return response
    }
}

/// A `UserDefaults` domain that lasts for one test and is deleted afterwards.
struct ThrowawayDefaults {
    let suiteName: String
    let defaults: UserDefaults

    init() throws {
        suiteName = "anilibertykit-tests-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
