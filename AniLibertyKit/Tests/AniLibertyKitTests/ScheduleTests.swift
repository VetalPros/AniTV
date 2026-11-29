@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Schedule decoding")
struct ScheduleTests {
    @Test("The schedule decodes into three day buckets")
    func bucketDecoding() throws {
        let snapshot = try JSONDecoder.aniLiberty.decode(ScheduleSnapshot.self, from: Fixtures.scheduleNow())

        #expect(snapshot.today.count == 1)
        #expect(snapshot.tomorrow.count == 1)
        #expect(snapshot.yesterday.count == 1)
        #expect(snapshot.today.first?.release.id == 10322)
        #expect(snapshot.tomorrow.first?.release.id == 8986)
        #expect(snapshot.yesterday.first?.release.id == 10293)
    }

    @Test("An entry with a published episode carries it with its publication date")
    func publishedEpisodeDecoding() throws {
        let snapshot = try JSONDecoder.aniLiberty.decode(ScheduleSnapshot.self, from: Fixtures.scheduleNow())
        let entry = try #require(snapshot.today.first)

        #expect(entry.fullSeasonIsReleased == false)
        // A plain Int on the wire, so the model must expose one.
        #expect(entry.nextReleaseEpisodeNumber == 10)

        let release = entry.release
        #expect(release.id == 10322)
        #expect(release.title.hasPrefix("Одолженная мной магия"))
        #expect(release.name.english == "Kashita Maryoku wa \"Revo Barai\" de Kyousei Choushuu")
        #expect(release.publishDay?.value == 7)
        #expect(release.publishDay?.description == "Воскресенье")
        #expect(release.isOngoing == true)
        #expect(release.alias == "kashita-maryoku-wa-revo-barai-de-kyousei-choushuu")

        let episode = try #require(entry.publishedReleaseEpisode)
        #expect(episode.ordinal == 9)
        #expect(episode.name == "Злоба")
        #expect(episode.hls1080 != nil)

        let expected = try #require(ISO8601DateFormatter().date(from: "2026-11-29T17:56:15+00:00"))
        #expect(episode.publishedAt == expected)
    }

    @Test("An entry whose day has not arrived has no published episode")
    func missingEpisodeDecoding() throws {
        let snapshot = try JSONDecoder.aniLiberty.decode(ScheduleSnapshot.self, from: Fixtures.scheduleNow())
        let entry = try #require(snapshot.tomorrow.first)

        #expect(entry.publishedReleaseEpisode == nil)
        #expect(entry.nextReleaseEpisodeNumber == 26)
        #expect(entry.fullSeasonIsReleased == false)
        #expect(entry.release.title == "Хеталия и страны Оси")
        #expect(entry.release.isOngoing == false)
    }

    @Test("A finished season sends a null next episode number")
    func finishedSeasonDecoding() throws {
        let snapshot = try JSONDecoder.aniLiberty.decode(ScheduleSnapshot.self, from: Fixtures.scheduleNow())
        let entry = try #require(snapshot.yesterday.first)

        #expect(entry.fullSeasonIsReleased == true)
        // The live payload sends null here, so the field cannot be a plain Int.
        #expect(entry.nextReleaseEpisodeNumber == nil)
        #expect(entry.publishedReleaseEpisode == nil)
        #expect(entry.release.id == 10293)
    }

    @Test("Episodes from the release detail have no publication date")
    func detailEpisodesHaveNoPublishedAt() throws {
        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())

        #expect(release.episodes.isEmpty == false)
        #expect(release.episodes.allSatisfy { $0.publishedAt == nil })
    }

    @Test("A missing day bucket decodes as an empty list")
    func missingBucketDecoding() throws {
        let payload = """
        { "today": [] }
        """

        let snapshot = try JSONDecoder.aniLiberty.decode(ScheduleSnapshot.self, from: Data(payload.utf8))
        #expect(snapshot.today.isEmpty)
        #expect(snapshot.tomorrow.isEmpty)
        #expect(snapshot.yesterday.isEmpty)
    }

    @Test("The schedule request goes to the /anime/schedule/now path")
    func scheduleRequest() async throws {
        let transport = try StubTransport.serving(Fixtures.scheduleNow())
        let client = AniLibertyClient(transport: transport)

        let snapshot = try await client.scheduleNow()

        #expect(snapshot.today.count == 1)
        #expect(await transport.requestCount() == 1)

        let recorded = await transport.recorded
        let request = try #require(recorded.first)
        #expect(request.url?.absoluteString == "https://aniliberty.top/api/v1/anime/schedule/now")
        #expect(request.method == "GET")
        #expect(request.accept == "application/json")
        #expect(request.userAgent == AniLibertyConfiguration.default.userAgent)
        #expect(request.timeout == 30)
        #expect(request.authorization == nil)
    }
}
