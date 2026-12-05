@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Progress history merge")
struct ProgressHistorySyncTests {
    static let alias = "shijou-saikyou-no-daimaou-murabito-a-ni-tensei-suru"
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let episode = UUID(uuidString: "b374ec00-def6-4a79-b732-c296fd960ef0") ?? UUID()

    // MARK: - Freshness

    @Test("A record a minute newer is applied with the embedded release and episode")
    func appliesNewer() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let local = Self.local(position: 100, updatedAt: Self.base)
        await store.save(local)

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: Self.episode,
                    time: 600,
                    isWatched: false,
                    updatedAt: Self.base.addingTimeInterval(60),
                    ordinal: 7,
                    duration: 1440,
                    title: "Новое имя",
                    poster: "/storage/releases/posters/9162/poster.webp"
                ),
            ]),
            for: .unwatched
        )
        let sync = Self.sync(server: server, store: store)

        let result = try await sync.syncFromHistory()

        #expect(result.applied == 1)
        #expect(result.unchanged == 0)
        #expect(result.skipped == 0)
        // The unwatched page plus the watched page: the status filters are disjoint.
        #expect(result.pages == 2)

        let merged = try #require(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode))
        #expect(merged.position == 600)
        #expect(merged.duration == 1440)
        #expect(merged.episodeOrdinal == 7)
        #expect(merged.releaseTitle == "Новое имя")
        #expect(merged.posterURL?.host() == "aniliberty.top")
        #expect(merged.updatedAt == Self.base.addingTimeInterval(60))
        #expect(merged.isFinished == false)
    }

    @Test("A server record older than the local one is not touched")
    func ignoresOlder() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let local = Self.local(position: 600, updatedAt: Self.base.addingTimeInterval(120))
        await store.save(local)

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: Self.episode,
                    time: 100,
                    isWatched: false,
                    updatedAt: Self.base,
                    ordinal: 1
                ),
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 0)
        #expect(result.unchanged == 1)
        #expect(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode) == local)
    }

    @Test("Five seconds newer is inside the thirty-second tolerance")
    func ignoresWithinTolerance() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let local = Self.local(position: 600, updatedAt: Self.base)
        await store.save(local)

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: Self.episode,
                    time: 700,
                    isWatched: false,
                    updatedAt: Self.base.addingTimeInterval(5),
                    ordinal: 1
                ),
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 0)
        #expect(result.unchanged == 1)
        #expect(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode)?.position == 600)
    }

    @Test("A newer server position below the local one never lowers it")
    func neverLowersPosition() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        await store.save(Self.local(position: 600, updatedAt: Self.base))

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: Self.episode,
                    time: 100,
                    isWatched: false,
                    updatedAt: Self.base.addingTimeInterval(60),
                    ordinal: 1
                ),
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 1)
        let merged = try #require(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode))
        #expect(merged.position == 600)
        #expect(merged.updatedAt == Self.base.addingTimeInterval(60))
    }

    // MARK: - Watched flag

    @Test("is_watched on the watched page marks the episode finished locally")
    func watchedMarksFinished() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        await store.save(Self.local(position: 100, updatedAt: Self.base))

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: Self.episode,
                    time: 1430,
                    isWatched: true,
                    updatedAt: Self.base.addingTimeInterval(60),
                    ordinal: 1,
                    duration: 1440
                ),
            ]),
            for: .watched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 1)
        let merged = try #require(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode))
        #expect(merged.isFinished)
        #expect(merged.isResumable == false)
        #expect(merged.position == 1430)
    }

    // MARK: - Missing timestamps

    @Test("A history entry without updated_at does not outrank the local pause")
    func missingServerTimestampDoesNotWin() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        // An hour ago, so a device-clock stamp on the server entry would be strictly newer.
        let local = Self.local(position: 600, updatedAt: Date(timeIntervalSinceNow: -3600))
        await store.save(local)

        // The service sometimes returns an entry without `updated_at`. It used to be stamped with
        // the device clock, which made it the newest record of the release forever.
        let otherEpisode = UUID()
        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: otherEpisode,
                    time: 5,
                    isWatched: false,
                    updatedAt: nil,
                    ordinal: 2
                ),
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 1)
        let merged = try #require(await store.progress(forReleaseAlias: Self.alias, episodeID: otherEpisode))
        #expect(merged.updatedAt == .distantPast)
        // The local pause is still the record «Продолжить» would resume.
        #expect(await store.resumableProgress(forReleaseAlias: Self.alias) == local)
        #expect(await store.progress(forReleaseAlias: Self.alias) == local)
    }

    // MARK: - Ordinals

    @Test("A fractional ordinal is not stored, a whole one is")
    func fractionalOrdinal() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let special = UUID()
        let regular = UUID()

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                HistoryJSON.entry(
                    episodeID: special,
                    time: 100,
                    isWatched: false,
                    updatedAt: Self.base.addingTimeInterval(60),
                    ordinal: 12.5
                ),
                HistoryJSON.entry(
                    episodeID: regular,
                    time: 200,
                    isWatched: false,
                    updatedAt: Self.base.addingTimeInterval(60),
                    ordinal: 3
                ),
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 2)
        let specialProgress = try #require(
            await store.progress(forReleaseAlias: Self.alias, episodeID: special)
        )
        let regularProgress = try #require(
            await store.progress(forReleaseAlias: Self.alias, episodeID: regular)
        )
        // 12.5 is the service's special; naming it "12" would be the wrong episode.
        #expect(specialProgress.episodeOrdinal == nil)
        #expect(regularProgress.episodeOrdinal == 3)
    }

    // MARK: - Failures and unreadable entries

    @Test("Without a session token nothing is read")
    func missingToken() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let server = ProgressServerDouble()
        let sync = ProgressHistorySync(
            server: server,
            tokens: InMemoryTokenStore(token: nil),
            progress: store
        )

        await #expect(throws: ProgressSyncError.notSignedIn) {
            _ = try await sync.syncFromHistory()
        }
        #expect(await server.historyRequests.isEmpty)
    }

    @Test("An entry without the embedded release is skipped, not guessed")
    func entryWithoutRelease() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let store = PlaybackProgressStore(defaults: throwaway.defaults)

        let server = ProgressServerDouble()
        try await server.setPage(
            HistoryJSON.page([
                [
                    "id": 1,
                    "time": 123,
                    "is_watched": false,
                    "updated_at": HistoryJSON.iso(Self.base.addingTimeInterval(60)),
                    "release_episode_id": Self.episode.uuidString.lowercased(),
                ],
            ]),
            for: .unwatched
        )

        let result = try await Self.sync(server: server, store: store).syncFromHistory()

        #expect(result.applied == 0)
        #expect(result.skipped == 1)
        #expect(await store.progress(forReleaseAlias: Self.alias, episodeID: Self.episode) == nil)
    }

    // MARK: - Helpers

    private static func local(position: Double, updatedAt: Date) -> PlaybackProgress {
        PlaybackProgress(
            releaseAlias: alias,
            episodeID: episode,
            position: position,
            duration: nil,
            updatedAt: updatedAt,
            releaseTitle: "Старое имя",
            posterURL: nil,
            episodeOrdinal: 1
        )
    }

    private static func sync(
        server: ProgressServerDouble,
        store: PlaybackProgressStore
    ) -> ProgressHistorySync {
        ProgressHistorySync(
            server: server,
            tokens: InMemoryTokenStore(token: "session-token"),
            progress: store
        )
    }
}

/// Builds history pages as the service sends them, through the real decoder.
private enum HistoryJSON {
    static func page(_ entries: [[String: Any]]) throws -> WatchHistoryPage {
        let body: [String: Any] = [
            "data": entries,
            "meta": [
                "pagination": [
                    "total": entries.count,
                    "current_page": 1,
                    "total_pages": 1,
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        return try JSONDecoder.aniLiberty.decode(WatchHistoryPage.self, from: data)
    }

    static func entry(
        episodeID: UUID,
        time: Double,
        isWatched: Bool,
        updatedAt: Date?,
        ordinal: Double,
        duration: Double? = nil,
        title: String = "Величайший повелитель демонов",
        poster: String? = nil
    ) -> [String: Any] {
        var episode: [String: Any] = [
            "id": episodeID.uuidString.lowercased(),
            "ordinal": ordinal,
        ]
        if let duration {
            episode["duration"] = duration
        }
        var release: [String: Any] = [
            "id": 9162,
            "alias": ProgressHistorySyncTests.alias,
            "name": ["main": title],
        ]
        if let poster {
            release["poster"] = ["src": poster]
        }
        episode["release"] = release
        var entry: [String: Any] = [
            "id": 1,
            "time": time,
            "is_watched": isWatched,
            "release_episode_id": episodeID.uuidString.lowercased(),
            "release_episode": episode,
        ]
        if let updatedAt {
            entry["updated_at"] = iso(updatedAt)
        }
        return entry
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
