@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Watch progress")
struct WatchProgressTests {
    private static let token = "session-token-never-logged"
    private static let episodeID = "b374ec00-def6-4a79-b732-c296fd960ef0"

    // MARK: - Decoding

    @Test("The timecode list decodes positional triples")
    func timecodeListDecoding() throws {
        let records = try JSONDecoder.aniLiberty.decode([WatchTimecode].self, from: Fixtures.watchTimecodes())

        #expect(records.count == 2)
        #expect(records[0].releaseEpisodeID == Self.episodeID)
        #expect(records[0].time == 123)
        #expect(records[0].isWatched == false)
        // The service sends the position as an integer when it happens to be one.
        #expect(records[1].time == 743.5)
        #expect(records[1].isWatched)
    }

    @Test("A history page decodes its entry, release and counters")
    func historyDecoding() throws {
        let page = try JSONDecoder.aniLiberty.decode(WatchHistoryPage.self, from: Fixtures.watchHistoryPage())

        #expect(page.entries.count == 1)
        let entry = try #require(page.entries.first)
        #expect(entry.view.releaseEpisodeID == Self.episodeID)
        #expect(entry.view.time == 123)
        #expect(entry.view.isWatched == false)
        #expect(entry.view.id == 265_012_806)
        #expect(entry.view.updatedAt != nil)

        let episode = try #require(entry.releaseEpisode)
        #expect(episode.ordinal == 1)
        #expect(episode.name == nil)
        let release = try #require(episode.release)
        #expect(release.id == 9162)
        #expect(release.alias == "shijou-saikyou-no-daimaou-murabito-a-ni-tensei-suru")
        #expect(release.name?.main.isEmpty == false)

        #expect(page.counts?.unwatched == 1)
        #expect(page.counts?.watched == 0)
        #expect(page.counts?.today == 1)
        #expect(page.total == 1)
        #expect(page.totalPages == 1)
        #expect(page.hasNextPage == false)
    }

    @Test("An episode view decodes the flat row")
    func episodeViewDecoding() throws {
        let view = try JSONDecoder.aniLiberty.decode(EpisodeWatchView.self, from: Fixtures.episodeTimecode())

        #expect(view.releaseEpisodeID == Self.episodeID)
        #expect(view.time == 123)
        #expect(view.isWatched == false)
        #expect(view.id == 265_012_806)
    }

    // MARK: - Requests

    @Test("An update writes the documented snake_case body")
    func updateBody() async throws {
        let transport = StubTransport.serving(Data(), status: 200)
        let client = AniLibertyClient(transport: transport, accountTransport: transport)
        let episodeID = try #require(UUID(uuidString: Self.episodeID))

        let mutation = try await client.updateWatchTimecodes(
            [WatchTimecodeUpdate(episodeID: episodeID, time: 123, isWatched: false)],
            token: Self.token
        )

        #expect(mutation.status == 200)
        #expect(mutation.isAccepted)
        #expect(mutation.payload.isEmpty)

        let request = try #require(await transport.recorded.first)
        #expect(request.url?.absoluteString == "https://aniliberty.top/api/v1/accounts/users/me/views/timecodes")
        #expect(request.method == "POST")
        #expect(request.authorization == "Bearer \(Self.token)")
        #expect(request.contentType == "application/json")

        let body = try #require(request.body)
        let items = try #require(try JSONSerialization.jsonObject(with: body) as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items[0]["release_episode_id"] as? String == Self.episodeID)
        #expect(items[0]["time"] as? Int == 123)
        #expect(items[0]["is_watched"] as? Bool == false)
        #expect(items[0].keys.count == 3)
    }

    @Test("A delete sends the identifiers in the body")
    func deleteBody() async throws {
        let transport = StubTransport.serving(Data(), status: 200)
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let mutation = try await client.deleteWatchTimecodes([Self.episodeID], token: Self.token)

        #expect(mutation.status == 200)
        let request = try #require(await transport.recorded.first)
        #expect(request.method == "DELETE")
        #expect(request.authorization == "Bearer \(Self.token)")

        let body = try #require(request.body)
        let items = try #require(try JSONSerialization.jsonObject(with: body) as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items[0]["release_episode_id"] as? String == Self.episodeID)
        #expect(items[0].keys.count == 1)
    }

    @Test("The deletion the queue sends matches the recorded request fixture")
    func deleteRequestMatchesFixture() async throws {
        let transport = StubTransport.serving(Data(), status: 200)
        let client = AniLibertyClient(transport: transport, accountTransport: transport)
        let episodeID = try #require(UUID(uuidString: Self.episodeID))

        let mutation = try await client.deleteTimecodes(episodeIDs: [episodeID], token: Self.token)

        #expect(mutation.status == 200)
        let request = try #require(await transport.recorded.first)
        #expect(request.url?.path(percentEncoded: false) == "/api/v1/accounts/users/me/views/timecodes")
        #expect(request.method == "DELETE")
        // A `DELETE` with a body is legal but unusual: the type has to be set explicitly, or the
        // service answers `422` for a body it does not read as JSON.
        #expect(request.contentType == "application/json")

        let sent = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: sent)
        // An array of objects, never a bare object.
        let items = try #require(object as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items.first?["release_episode_id"] as? String == Self.episodeID)
        let expected = try #require(
            try JSONSerialization.jsonObject(
                with: Fixtures.data(named: "timecodes_delete_request")
            ) as? [[String: Any]]
        )
        #expect(items.count == expected.count)
        #expect(NSDictionary(dictionary: items[0]).isEqual(to: expected[0]))
    }

    @Test("The history request carries the filters and clamps the page size")
    func historyRequest() async throws {
        let transport = try StubTransport.serving(Fixtures.watchHistoryPage())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let answer = try await client.watchHistory(
            token: Self.token,
            period: .today,
            status: .unwatched,
            page: 2,
            limit: 200
        )

        #expect(answer.status == 200)
        #expect(answer.value.entries.count == 1)

        let request = try #require(await transport.recorded.first)
        let url = try #require(request.url?.absoluteString)
        #expect(url.hasPrefix("https://aniliberty.top/api/v1/accounts/users/me/views/history?"))
        #expect(url.contains("page=2"))
        // 200 is past the paginated endpoints' maximum, so it goes out as 50.
        #expect(url.contains("limit=50"))
        #expect(url.contains("f%5Bperiod%5D=today"))
        #expect(url.contains("f%5Bstatus%5D=unwatched"))
        #expect(request.authorization == "Bearer \(Self.token)")
    }

    @Test("An incremental read asks only for newer records")
    func sinceParameter() async throws {
        let transport = StubTransport.serving(Data("[]".utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)
        let since = try #require(ISO8601DateFormatter().date(from: "2026-12-02T14:00:00Z"))

        _ = try await client.watchTimecodes(token: Self.token, since: since)

        let request = try #require(await transport.recorded.first)
        let url = try #require(request.url?.absoluteString)
        #expect(url.contains("since=2026-12-02"))
        #expect(url.contains("14"))
    }

    // MARK: - Refusals

    @Test("A read without a session asks unauthenticated and surfaces 403")
    func refusedRead() async throws {
        let transport = StubTransport.serving(
            Data(#"{"message":"This action is unauthorized."}"#.utf8),
            status: 403
        )
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        await #expect(throws: AniLibertyError.httpStatus(403)) {
            _ = try await client.watchTimecodes(token: nil)
        }

        let request = try #require(await transport.recorded.first)
        #expect(request.authorization == nil)
    }

    @Test("A refused write keeps its status and body instead of throwing")
    func refusedWriteKeepsBody() async throws {
        let message = "The 0.release_episode_id field must be exactly 36 characters."
        let payload = Data(#"{"errors":{"0.release_episode_id":["\#(message)"]}}"#.utf8)
        let transport = StubTransport.serving(payload, status: 422)
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let mutation = try await client.updateWatchTimecodes(
            [WatchTimecodeUpdate(releaseEpisodeID: "not-a-uuid", time: 10, isWatched: false)],
            token: Self.token
        )

        #expect(mutation.status == 422)
        #expect(mutation.isAccepted == false)
        #expect(mutation.text.contains("release_episode_id"))
    }

    @Test("An episode without progress answers 404")
    func missingEpisodeView() async throws {
        let transport = StubTransport.serving(Data(), status: 404)
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        await #expect(throws: AniLibertyError.httpStatus(404)) {
            _ = try await client.episodeWatchView(releaseEpisodeID: Self.episodeID, token: Self.token)
        }

        let request = try #require(await transport.recorded.first)
        #expect(request.url?.path == "/api/v1/anime/releases/episodes/\(Self.episodeID)/timecode")
    }
}
