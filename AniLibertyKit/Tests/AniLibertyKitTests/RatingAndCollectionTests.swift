@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Release rating and collections")
struct RatingAndCollectionTests {
    private static let token = "session-token-never-logged"

    // MARK: - Own rating

    @Test("The own rating is a GET with the bearer token")
    func ownRatingRequest() async throws {
        let transport = StubTransport.serving(Data(#"{"release_id":9000,"score":7}"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let rating = try await client.releaseRating(releaseID: 9000, token: Self.token)

        #expect(rating == ReleaseRating(releaseID: 9000, score: 7))
        let request = try #require(await transport.recorded.first)
        #expect(request.url?.path(percentEncoded: false) == "/api/v1/anime/releases/9000/rating")
        #expect(request.method == "GET")
        #expect(request.accept == "application/json")
        #expect(request.authorization == "Bearer \(Self.token)")
        #expect(request.body == nil)
    }

    @Test("An unrated release answers a null score")
    func nullScore() async throws {
        let transport = StubTransport.serving(Data(#"{"release_id":9000,"score":null}"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let rating = try await client.releaseRating(releaseID: 9000, token: Self.token)

        #expect(rating.releaseID == 9000)
        #expect(rating.score == nil)
    }

    @Test("A new score is posted as an integer and returned")
    func postRating() async throws {
        let transport = StubTransport.serving(Data(#"{"release_id":9000,"score":9}"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let rating = try await client.rateRelease(9, releaseID: 9000, token: Self.token)

        #expect(rating == ReleaseRating(releaseID: 9000, score: 9))
        let request = try #require(await transport.recorded.first)
        #expect(request.url?.path(percentEncoded: false) == "/api/v1/anime/releases/9000/rating")
        #expect(request.method == "POST")
        #expect(request.contentType == "application/json")
        #expect(request.authorization == "Bearer \(Self.token)")

        let body = try Self.jsonObject(#require(request.body))
        #expect(body["score"] as? Int == 9)
        // The schema says `integer`; a quoted number would be a different document.
        #expect(body["score"] as? String == nil)
        #expect(body.count == 1)
    }

    @Test("Scores outside 1...10 are clamped before they reach the service")
    func scoreClamping() async throws {
        let transport = StubTransport.serving(Data(#"{"release_id":9000,"score":10}"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        _ = try await client.rateRelease(42, releaseID: 9000, token: Self.token)
        let firstRequest = await transport.recorded.first
        let tooHigh = try Self.jsonObject(#require(firstRequest?.body))
        #expect(tooHigh["score"] as? Int == 10)

        _ = try await client.rateRelease(-3, releaseID: 9000, token: Self.token)
        let lastRequest = await transport.recorded.last
        let tooLow = try Self.jsonObject(#require(lastRequest?.body))
        #expect(tooLow["score"] as? Int == 1)
    }

    @Test("Removing the score is a DELETE without a body")
    func deleteRating() async throws {
        let transport = StubTransport.serving(Data(#"{"release_id":9000,"score":null}"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let rating = try await client.removeRating(releaseID: 9000, token: Self.token)

        #expect(rating == ReleaseRating(releaseID: 9000, score: nil))
        let request = try #require(await transport.recorded.first)
        #expect(request.url?.path(percentEncoded: false) == "/api/v1/anime/releases/9000/rating")
        #expect(request.method == "DELETE")
        #expect(request.authorization == "Bearer \(Self.token)")
        #expect(request.body == nil)
    }

    @Test("An expired session maps to the HTTP status, not a new error type")
    func ratingAuthorizationErrors() async throws {
        for status in [401, 403] {
            let transport = StubTransport.serving(
                Data(#"{"message":"This action is unauthorized."}"#.utf8),
                status: status
            )
            let client = AniLibertyClient(transport: transport, accountTransport: transport)

            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.releaseRating(releaseID: 9000, token: Self.token)
            }
            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.rateRelease(7, releaseID: 9000, token: Self.token)
            }
            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.removeRating(releaseID: 9000, token: Self.token)
            }
        }
    }

    // MARK: - Collections

    @Test("Adding to a collection posts an array with the enum raw value")
    func addToCollection() async throws {
        let transport = StubTransport.serving(Data(#"[[10272,"WATCHING"]]"#.utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let memberships = try await client.addToCollection(10272, collection: .watching, token: Self.token)

        #expect(memberships.count == 1)
        #expect(memberships.first?.releaseID == 10272)
        #expect(memberships.first?.collection == .watching)

        let request = try #require(await transport.recorded.first)
        #expect(
            request.url?.path(percentEncoded: false)
                == "/api/v1/accounts/users/me/collections"
        )
        #expect(request.method == "POST")
        #expect(request.contentType == "application/json")
        #expect(request.authorization == "Bearer \(Self.token)")

        let body = try Self.jsonArray(#require(request.body))
        #expect(body.count == 1)
        #expect(body.first?["release_id"] as? Int == 10272)
        #expect(body.first?["type_of_collection"] as? String == "WATCHING")
    }

    @Test("Removing from collections sends only the release identifier")
    func removeFromCollections() async throws {
        let transport = StubTransport.serving(Data("[]".utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let memberships = try await client.removeFromCollections(10272, token: Self.token)
        #expect(memberships.isEmpty)

        let request = try #require(await transport.recorded.first)
        #expect(
            request.url?.path(percentEncoded: false)
                == "/api/v1/accounts/users/me/collections"
        )
        #expect(request.method == "DELETE")
        #expect(request.authorization == "Bearer \(Self.token)")

        let body = try Self.jsonArray(#require(request.body))
        #expect(body.count == 1)
        #expect(body.first?["release_id"] as? Int == 10272)
        #expect(body.first?["type_of_collection"] == nil)
    }

    @Test("Collection memberships are a GET with positional pairs")
    func collectionMembershipsRequest() async throws {
        // SYNTHESIZED fixture: see Fixtures/README.md — no account exists to record one.
        let transport = try StubTransport.serving(Fixtures.collectionMemberships())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let memberships = try await client.collectionMemberships(token: Self.token)

        #expect(memberships.map(\.releaseID) == [10272, 10359, 10308])
        #expect(memberships.map(\.collection) == [.watching, .planned, .watched])

        let request = try #require(await transport.recorded.first)
        #expect(
            request.url?.path(percentEncoded: false)
                == "/api/v1/accounts/users/me/collections/ids"
        )
        #expect(request.method == "GET")
        #expect(request.authorization == "Bearer \(Self.token)")
        #expect(request.body == nil)
    }

    @Test("Collection releases decode into the catalogue page")
    func collectionReleasesDecoding() async throws {
        // SYNTHESIZED fixture: see Fixtures/README.md — no account exists to record one.
        let transport = try StubTransport.serving(Fixtures.collectionReleases())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let page = try await client.collectionReleases(.watching, token: Self.token, page: 1, limit: 2)

        let request = try #require(await transport.recorded.first)
        #expect(
            request.url?.path(percentEncoded: false)
                == "/api/v1/accounts/users/me/collections/releases"
        )
        #expect(request.method == "GET")
        #expect(request.authorization == "Bearer \(Self.token)")
        #expect(request.body == nil)
        let query = try #require(request.url?.query(percentEncoded: false))
        #expect(query.contains("type_of_collection=WATCHING"))
        #expect(query.contains("page=1"))
        #expect(query.contains("limit=2"))

        #expect(page.total == 2)
        #expect(page.releases.count == 2)
        #expect(page.perPage == 2)
        #expect(page.currentPage == 1)
        #expect(page.hasNextPage == false)
        #expect(page.releases.first?.alias == "magicalexplorer")
        // The envelope carries episodes; the release decoder sorts them by ordinal.
        let episodes = try #require(page.releases.first?.episodes)
        #expect(episodes.map(\.ordinal) == [1, 2])
        #expect(episodes.first?.hls1080 != nil)
    }

    @Test("Collection releases are clamped and send the enum raw value")
    func collectionReleasesClamping() async throws {
        for type in CollectionType.allCases {
            let transport = try StubTransport.serving(Fixtures.collectionReleasesEmpty())
            let client = AniLibertyClient(transport: transport, accountTransport: transport)

            _ = try await client.collectionReleases(type, token: Self.token, page: 0, limit: 500)

            let request = try #require(await transport.recorded.first)
            let query = try #require(request.url?.query(percentEncoded: false))
            #expect(query.contains("type_of_collection=\(type.rawValue)"))
            #expect(query.contains("page=1"))
            #expect(query.contains("limit=50"))
        }
    }

    @Test("An empty collection page decodes to an empty page, not an error")
    func collectionReleasesEmpty() async throws {
        let transport = try StubTransport.serving(Fixtures.collectionReleasesEmpty())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let page = try await client.collectionReleases(.planned, token: Self.token)

        #expect(page.releases.isEmpty)
        #expect(page.total == 0)
        #expect(page.currentPage == 1)
        #expect(page.hasNextPage == false)
    }

    @Test("Collection releases map an expired session to the HTTP status")
    func collectionReleasesAuthorizationErrors() async throws {
        for status in [401, 403] {
            let transport = StubTransport.serving(
                Data(#"{"message":"This action is unauthorized."}"#.utf8),
                status: status
            )
            let client = AniLibertyClient(transport: transport, accountTransport: transport)

            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.collectionReleases(.watching, token: Self.token)
            }
        }
    }

    @Test("One membership is looked up by release id")
    func singleCollectionMembership() async throws {
        let transport = try StubTransport.serving(Fixtures.collectionMemberships())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let collection = try await client.collectionMembership(for: 10359, token: Self.token)
        #expect(collection == .planned)

        // A release that is in no collection is a normal answer, not an error.
        let missing = try await client.collectionMembership(for: 999, token: Self.token)
        #expect(missing == nil)
        #expect(await transport.requestCount() == 2)
    }

    @Test("An empty membership list decodes to nothing")
    func emptyCollectionMemberships() async throws {
        let transport = StubTransport.serving(Data("[]".utf8))
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        #expect(try await client.collectionMemberships(token: Self.token).isEmpty)
        #expect(try await client.collectionMembership(for: 1, token: Self.token) == nil)
    }

    @Test("Membership authorization errors stay plain HTTP statuses")
    func membershipAuthorizationErrors() async throws {
        for status in [401, 403] {
            let transport = StubTransport.serving(
                Data(#"{"message":"This action is unauthorized."}"#.utf8),
                status: status
            )
            let client = AniLibertyClient(transport: transport, accountTransport: transport)

            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.collectionMemberships(token: Self.token)
            }
            await #expect(throws: AniLibertyError.httpStatus(status)) {
                _ = try await client.collectionMembership(for: 10272, token: Self.token)
            }
        }
    }

    @Test("The five collection types keep the raw values the API expects")
    func collectionRawValues() {
        #expect(
            CollectionType.allCases.map(\.rawValue)
                == ["PLANNED", "WATCHED", "WATCHING", "POSTPONED", "ABANDONED"]
        )
        #expect(CollectionType(rawValue: "WATCHING") == .watching)
        #expect(CollectionType(rawValue: "UNKNOWN") == nil)
    }

    @Test("Every collection type serializes as its enum value")
    func collectionSerialization() async throws {
        for type in CollectionType.allCases {
            let transport = StubTransport.serving(Data("[]".utf8))
            let client = AniLibertyClient(transport: transport, accountTransport: transport)

            _ = try await client.addToCollection(1, collection: type, token: Self.token)

            let request = await transport.recorded.first
            let body = try Self.jsonArray(#require(request?.body))
            #expect(body.first?["type_of_collection"] as? String == type.rawValue)
        }
    }

    @Test("A bodyless success from a mutation is not a decoding error")
    func emptyMutationAnswers() async throws {
        let transport = StubTransport.serving(Data())
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let rated = try await client.rateRelease(6, releaseID: 9000, token: Self.token)
        #expect(rated == ReleaseRating(releaseID: 9000, score: 6))

        let removed = try await client.removeRating(releaseID: 9000, token: Self.token)
        #expect(removed == ReleaseRating(releaseID: 9000, score: nil))

        #expect(try await client.addToCollection(9000, collection: .planned, token: Self.token).isEmpty)
        #expect(try await client.removeFromCollections(9000, token: Self.token).isEmpty)
    }

    @Test("Collection authorization errors stay plain HTTP statuses")
    func collectionAuthorizationError() async throws {
        let transport = StubTransport.serving(
            Data(#"{"message":"This action is unauthorized."}"#.utf8),
            status: 403
        )
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        await #expect(throws: AniLibertyError.httpStatus(403)) {
            _ = try await client.addToCollection(9000, collection: .watching, token: Self.token)
        }
        await #expect(throws: AniLibertyError.httpStatus(403)) {
            _ = try await client.removeFromCollections(9000, token: Self.token)
        }
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any])
    }

    private static func jsonArray(_ data: Data) throws -> [[String: Any]] {
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [[String: Any]])
    }
}
