@testable import AniLibertyKit
import Foundation
import Testing

/// Decoding and requesting the three extras of the release page: the staff credits, the collection
/// counters and the franchise with its related parts.
@Suite("Release extras")
struct ReleaseSectionsTests {
    // MARK: Staff

    @Test("The detail payload carries its staff credits")
    func staffDecoding() throws {
        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())

        #expect(release.members.count == 7)
        let first = try #require(release.members.first)
        #expect(first.nickname == "Dejz")
        #expect(first.roleTitle == "Озвучка")
        #expect(first.initial == "D")
        // Most credits have no account behind them; the app draws the initial instead of an avatar.
        #expect(first.userID == nil)
        #expect(first.avatarURL == nil)

        let credited = try #require(release.members.first { $0.nickname == "Violin" })
        #expect(credited.roleTitle == "Работа со звуком")
        #expect(credited.userID == 332_791)
        let avatar = try #require(credited.avatarURL)
        #expect(avatar.host() == "aniliberty.top")
        #expect(avatar.path().contains("/storage/users/avatars/3327/332791/"))
        // The optimised thumbnail is preferred: the grid draws it small.
        #expect(avatar.pathExtension == "webp")

        // A Cyrillic nickname keeps its first letter.
        let cyrillic = try #require(release.members.first { $0.nickname == "Гусь Борис" })
        #expect(cyrillic.initial == "Г")
    }

    @Test("The feed does not pay for staff credits")
    func staffAbsentFromFeed() throws {
        let releases = try JSONDecoder.aniLiberty.decode([Release].self, from: Fixtures.latestReleases())

        #expect(releases.filter { !$0.members.isEmpty }.isEmpty)
    }

    @Test("A credit without a role or a nickname still decodes")
    func tolerantMember() throws {
        let payload = """
        { "id": "0b4a5d5e-8f66-4f0f-9c2e-3a4b5c6d7e8f" }
        """

        let member = try JSONDecoder.aniLiberty.decode(ReleaseMember.self, from: Data(payload.utf8))
        #expect(member.id == "0b4a5d5e-8f66-4f0f-9c2e-3a4b5c6d7e8f")
        #expect(member.nickname.isEmpty)
        #expect(member.roleTitle == nil)
        #expect(member.avatarURL == nil)
        #expect(member.initial == "?")
    }

    // MARK: Collections

    @Test("The detail payload carries all five collection counters")
    func collectionCounters() throws {
        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())

        #expect(release.plannedCollectionCount == 405)
        #expect(release.watchingCollectionCount == 871)
        #expect(release.watchedCollectionCount == 12)
        #expect(release.postponedCollectionCount == 20)
        #expect(release.abandonedCollectionCount == 17)
        #expect(release.favoritesCount == 7609)
    }

    @Test("A payload without counters leaves them nil instead of failing")
    func countersAbsent() throws {
        let payload = """
        { "id": 7, "alias": "bare", "name": { "main": "Голый" } }
        """

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Data(payload.utf8))
        #expect(release.plannedCollectionCount == nil)
        #expect(release.watchingCollectionCount == nil)
        #expect(release.watchedCollectionCount == nil)
        #expect(release.postponedCollectionCount == nil)
        #expect(release.abandonedCollectionCount == nil)
        #expect(release.favoritesCount == nil)
        #expect(release.members.isEmpty)
    }

    // MARK: Franchise

    @Test("A franchise decodes with its parts ordered and its aggregates")
    func franchiseDecoding() throws {
        let franchises = try JSONDecoder.aniLiberty.decode([Franchise].self, from: Fixtures.franchisesForRelease())

        #expect(franchises.count == 1)
        let franchise = try #require(franchises.first)
        #expect(franchise.id == "f98f181e-769c-4928-b12e-e9486dfd32a9")
        #expect(franchise.name == "Клинок, рассекающий демонов")
        #expect(franchise.nameEnglish == "Kimetsu no Yaiba")
        #expect(franchise.firstYear == 2019)
        #expect(franchise.lastYear == 2025)
        #expect(franchise.totalEpisodes == 69)
        #expect(franchise.durationSeconds == 115_659)
        #expect(franchise.partCount == 3)
        #expect(franchise.hasSeveralParts)
        #expect(franchise.yearRange == 2019 ... 2025)
        #expect(franchise.episodeCount == 69)

        // The fixture keeps sort orders 1, 5 and 7 out of eight parts.
        #expect(franchise.releases.map(\.releaseID) == [8325, 9093, 9660])
        #expect(franchise.releases.map(\.sortOrder) == [1, 5, 7])

        let first = try #require(franchise.releases.first)
        #expect(first.release.title == "Клинок, рассекающий демонов")
        #expect(first.release.year == 2019)
        #expect(first.release.posterURL != nil)
        // The embedded release is the catalogue shape: no episodes, no staff.
        #expect(first.release.episodes.isEmpty)
        #expect(first.release.members.isEmpty)
    }

    @Test("An empty franchise list is a normal answer")
    func franchiseEmpty() throws {
        let franchises = try JSONDecoder.aniLiberty.decode([Franchise].self, from: Fixtures.franchisesEmpty())

        #expect(franchises.isEmpty)
    }

    @Test("A franchise without parts or aggregates still decodes")
    func franchiseMinimal() throws {
        let payload = """
        { "id": "9f7649af-aeb9-42e8-8167-98bfa4eba36e", "name": "7 семян" }
        """

        let franchise = try JSONDecoder.aniLiberty.decode(Franchise.self, from: Data(payload.utf8))
        #expect(franchise.name == "7 семян")
        #expect(franchise.releases.isEmpty)
        #expect(franchise.hasSeveralParts == false)
        #expect(franchise.yearRange == nil)
        #expect(franchise.episodeCount == nil)
        #expect(franchise.durationSeconds == nil)
    }

    @Test("The parts fall back to their own years when the aggregate is missing")
    func franchiseYearsFromParts() throws {
        let payload = """
        {
          "id": "f98f181e-769c-4928-b12e-e9486dfd32a9",
          "name": "Клинок",
          "franchise_releases": [
            {
              "release_id": 2, "sort_order": 2,
              "release": {
                "id": 2, "alias": "second", "name": { "main": "Второй" },
                "year": 2024, "episodes_total": 12
              }
            },
            {
              "release_id": 1, "sort_order": 1,
              "release": {
                "id": 1, "alias": "first", "name": { "main": "Первый" },
                "year": 2019, "episodes_total": 26
              }
            }
          ]
        }
        """

        let franchise = try JSONDecoder.aniLiberty.decode(Franchise.self, from: Data(payload.utf8))
        #expect(franchise.releases.map(\.releaseID) == [1, 2])
        #expect(franchise.yearRange == 2019 ... 2024)
        #expect(franchise.episodeCount == 38)
    }

    // MARK: Client

    @Test("The franchises of a release are requested by its identifier")
    func franchisesForReleaseRequest() async throws {
        let transport = try StubTransport.serving(Fixtures.franchisesForRelease())
        let client = AniLibertyClient(transport: transport)

        let franchises = try await client.franchise(forRelease: 9660)

        #expect(franchises.count == 1)
        let recorded = await transport.recorded
        let request = try #require(recorded.first)
        #expect(request.url?.absoluteString == "https://aniliberty.top/api/v1/anime/franchises/release/9660")
        #expect(request.method == "GET")
        #expect(request.userAgent == AniLibertyConfiguration.default.userAgent)
    }

    @Test("A franchise is requested by its UUID")
    func franchiseByIDRequest() async throws {
        // The single-object endpoint embeds the same franchise, so the array fixture is unwrapped.
        let raw = try Fixtures.franchisesForRelease()
        let array = try JSONSerialization.jsonObject(with: raw) as? [Any]
        let object = try #require(array?.first)
        let single = try JSONSerialization.data(withJSONObject: object)
        let transport = StubTransport.serving(single)
        let client = AniLibertyClient(transport: transport)

        let franchise = try await client.franchise(id: "f98f181e-769c-4928-b12e-e9486dfd32a9")

        #expect(franchise.name == "Клинок, рассекающий демонов")
        #expect(franchise.releases.count == 3)
        let recorded = await transport.recorded
        let request = try #require(recorded.first)
        let expected = "https://aniliberty.top/api/v1/anime/franchises/f98f181e-769c-4928-b12e-e9486dfd32a9"
        #expect(request.url?.absoluteString == expected)
    }
}
