@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Release metadata")
struct ReleaseMetadataTests {
    @Test("The recorded detail carries external ratings, the publish day and the breakdown")
    func detailMetadata() throws {
        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())

        let shikimori = try #require(release.shikimori)
        #expect(shikimori.id == 60948)
        #expect(shikimori.url?.absoluteString == "https://shikimori.io/animes/60948")
        #expect(shikimori.votes == 355)
        #expect(shikimori.rating == 7.61)

        let mal = try #require(release.mal)
        #expect(mal.id == 60948)
        #expect(mal.url?.host() == "myanimelist.net")
        #expect(mal.votes == 4704)
        #expect(mal.rating == 6.84)

        let publishDay = try #require(release.publishDay)
        #expect(publishDay.value == 1)
        #expect(publishDay.description == "Понедельник")

        #expect(release.isInProduction == true)
        #expect(release.averageDurationOfEpisode == 24)
        #expect(release.commentsCount == 27)

        let breakdown = try #require(release.ratingBreakdown)
        #expect(breakdown.count(for: 8) == 1)
        #expect(breakdown.count(for: 1) == 0)
        #expect(breakdown.count(for: 0) == 0)
        #expect(breakdown.count(for: 11) == 0)
        #expect(breakdown.totalCount == 1)
        #expect(breakdown.isEmpty == false)
        #expect(RatingBreakdown.possibleScores == 1 ... 10)
    }

    @Test("The live feed fragment decodes the stringly-keyed distribution")
    func liveFeedFragment() throws {
        let releases = try JSONDecoder.aniLiberty.decode([Release].self, from: Fixtures.releaseMetadata())
        #expect(releases.count == 2)

        let first = try #require(releases.first)
        #expect(first.id == 10272)
        #expect(first.shikimori?.id == 63061)
        #expect(first.shikimori?.rating == 7.65)
        #expect(first.mal?.url?.host() == "myanimelist.net")
        #expect(first.mal?.votes == 4323)
        #expect(first.mal?.rating == 7.1)
        #expect(first.publishDay?.value == 6)
        #expect(first.publishDay?.description == "Суббота")
        #expect(first.isInProduction == true)
        #expect(first.averageDurationOfEpisode == 23)
        #expect(first.commentsCount == 15)
        #expect(first.averageRating == 9.32)
        #expect(first.ratingVotes == 28)

        let breakdown = try #require(first.ratingBreakdown)
        #expect(breakdown.count(for: 3) == 1)
        #expect(breakdown.count(for: 8) == 3)
        #expect(breakdown.count(for: 9) == 6)
        #expect(breakdown.count(for: 10) == 18)
        #expect(breakdown.count(for: 2) == 0)
        #expect(breakdown.totalCount == 28)

        // The same live response carries null sub-values: zero votes and no score yet.
        let second = try #require(releases.last)
        #expect(second.id == 10359)
        #expect(second.shikimori?.votes == 0)
        #expect(second.shikimori?.rating == nil)
        #expect(second.mal?.rating == nil)
        #expect(second.averageDurationOfEpisode == nil)
        #expect(second.ratingBreakdown?.count(for: 10) == 30)
    }

    @Test("Removing any single new field keeps the release decodable")
    func singleFieldAbsence() throws {
        let base = try Self.jsonObject(Fixtures.releaseDetail())
        let keys = [
            "shikimori",
            "mal",
            "publish_day",
            "is_in_production",
            "average_duration_of_episode",
            "comments_count",
            "rating",
        ]

        for key in keys {
            var stripped = base
            stripped.removeValue(forKey: key)
            let release = try JSONDecoder.aniLiberty.decode(
                Release.self,
                from: JSONSerialization.data(withJSONObject: stripped)
            )
            #expect(release.id == 10308)

            switch key {
            case "shikimori":
                #expect(release.shikimori == nil)
                #expect(release.mal != nil)
            case "mal":
                #expect(release.mal == nil)
                #expect(release.shikimori != nil)
            case "publish_day":
                #expect(release.publishDay == nil)
            case "is_in_production":
                #expect(release.isInProduction == nil)
            case "average_duration_of_episode":
                #expect(release.averageDurationOfEpisode == nil)
            case "comments_count":
                #expect(release.commentsCount == nil)
            case "rating":
                #expect(release.averageRating == nil)
                #expect(release.ratingVotes == nil)
                #expect(release.ratingBreakdown == nil)
            default:
                Issue.record("Unexpected key \(key) in the absence test.")
            }
        }
    }

    @Test("A rating without a distribution keeps its average and votes")
    func ratingWithoutDistribution() throws {
        var stripped = try Self.jsonObject(Fixtures.releaseDetail())
        var rating = try #require(stripped["rating"] as? [String: Any])
        rating.removeValue(forKey: "distribution")
        stripped["rating"] = rating

        let release = try JSONDecoder.aniLiberty.decode(
            Release.self,
            from: JSONSerialization.data(withJSONObject: stripped)
        )
        #expect(release.averageRating == 8)
        #expect(release.ratingVotes == 1)
        #expect(release.ratingBreakdown == nil)
    }

    @Test("The breakdown ignores unknown scores and reads missing ones as zero")
    func breakdownTolerance() throws {
        let payload = Data(#"""
        {
          "id": 7,
          "alias": "seven",
          "name": { "main": "Семь" },
          "rating": {
            "average": 7.5,
            "votes": 4,
            "distribution": { "1": 2, "10": 1, "11": 5, "zero": 3 }
          }
        }
        """#.utf8)

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: payload)
        let breakdown = try #require(release.ratingBreakdown)
        #expect(breakdown.count(for: 1) == 2)
        #expect(breakdown.count(for: 10) == 1)
        #expect(breakdown.count(for: 11) == 0)
        #expect(breakdown.count(for: 5) == 0)
        #expect(breakdown.totalCount == 3)
        #expect(breakdown.isEmpty == false)
        #expect(release.averageRating == 7.5)
        #expect(release.ratingVotes == 4)
    }

    @Test("An undecodable distribution costs only the breakdown")
    func brokenDistribution() throws {
        let payload = Data(#"""
        {
          "id": 8,
          "alias": "eight",
          "name": { "main": "Восемь" },
          "rating": { "average": null, "votes": 0, "distribution": { "1": "many" } }
        }
        """#.utf8)

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: payload)
        let breakdown = try #require(release.ratingBreakdown)
        #expect(breakdown.isEmpty)
        #expect(breakdown.totalCount == 0)
        #expect(breakdown.count(for: 1) == 0)
        #expect(release.averageRating == nil)
        #expect(release.ratingVotes == 0)
    }

    @Test("External links keep their escaping and unusable URLs become nil")
    func externalRatingURLs() throws {
        let payload = Data(#"""
        {
          "id": 9,
          "alias": "links",
          "name": { "main": "Ссылки" },
          "shikimori": {
            "id": 63061,
            "url": "  https://shikimori.io/animes/63061?search=%D0%BC%D0%B0%D1%81%D0%BA%D0%B0&page=1  ",
            "votes": 266,
            "rating": 7.65
          },
          "mal": {
            "id": 63061,
            "url": "not a url",
            "votes": null,
            "rating": null
          }
        }
        """#.utf8)

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: payload)

        let shikimori = try #require(release.shikimori)
        #expect(
            shikimori.url?.absoluteString
                == "https://shikimori.io/animes/63061?search=%D0%BC%D0%B0%D1%81%D0%BA%D0%B0&page=1"
        )
        #expect(shikimori.url?.query(percentEncoded: false) == "search=маска&page=1")

        let mal = try #require(release.mal)
        #expect(mal.id == 63061)
        #expect(mal.url == nil)
        #expect(mal.votes == nil)
        #expect(mal.rating == nil)
    }

    @Test("A null external rating stays nil instead of failing the release")
    func nullExternalRatings() throws {
        let payload = Data(#"""
        {
          "id": 10,
          "alias": "no-links",
          "name": { "main": "Без ссылок" },
          "shikimori": null,
          "mal": null,
          "publish_day": null
        }
        """#.utf8)

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: payload)
        #expect(release.shikimori == nil)
        #expect(release.mal == nil)
        #expect(release.publishDay == nil)
    }

    @Test("The publish day keeps a missing label and a missing number apart")
    func publishDayTolerance() throws {
        let payload = Data(#"""
        {
          "id": 11,
          "alias": "day",
          "name": { "main": "День" },
          "publish_day": { "value": 7 }
        }
        """#.utf8)

        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: payload)
        let publishDay = try #require(release.publishDay)
        #expect(publishDay.value == 7)
        #expect(publishDay.description == nil)
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any])
    }
}
