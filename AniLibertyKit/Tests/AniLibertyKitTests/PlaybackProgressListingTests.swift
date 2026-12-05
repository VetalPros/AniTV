@testable import AniLibertyKit
import Foundation
import Testing

/// The listing side of ``PlaybackProgressStore``: «Продолжить просмотр» reads many releases
/// at once, unlike the single-release lookups in ``PlaybackProgressStoreTests``.
@Suite("Playback progress listing")
struct PlaybackProgressListingTests {
    private static let firstAlias = "mezametara-saikyou-soubi"
    private static let secondAlias = "another-release"
    private static let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("The listing answers the latest record of each release, newest first")
    func recentListing() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let olderEpisode = UUID()
        let newerEpisode = UUID()
        let second = Self.progress(
            alias: Self.secondAlias,
            position: 100,
            duration: 1440,
            updatedAt: Self.baseDate.addingTimeInterval(60),
            releaseTitle: "Второй релиз",
            posterURL: URL(string: "https://aniliberty.top/storage/releases/posters/2/poster.webp"),
            episodeOrdinal: 2
        )
        await store.save(
            Self.progress(
                episodeID: olderEpisode,
                position: 900,
                duration: 1440,
                updatedAt: Self.baseDate
            )
        )
        await store.save(second)
        await store.save(
            Self.progress(
                episodeID: newerEpisode,
                position: 640,
                duration: 1440,
                updatedAt: Self.baseDate.addingTimeInterval(120)
            )
        )

        let recent = await store.recentProgress(limit: 10)

        // One entry per release, not one per episode.
        #expect(recent.map(\.releaseAlias) == [Self.firstAlias, Self.secondAlias])
        // The newest episode of the first release wins, exactly like the single lookup.
        #expect(recent.first?.episodeID == newerEpisode)
        #expect(recent.last == second)
        #expect(recent.last?.releaseTitle == "Второй релиз")
        #expect(recent.last?.episodeOrdinal == 2)
        #expect(recent.last?.posterURL?.absoluteString.hasSuffix("poster.webp") == true)
    }

    @Test("The listing honours the limit and answers nothing for a non-positive one")
    func recentListingLimit() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        await store.save(
            Self.progress(
                alias: Self.firstAlias,
                position: 100,
                duration: 1440,
                updatedAt: Self.baseDate
            )
        )
        await store.save(
            Self.progress(
                alias: Self.secondAlias,
                position: 200,
                duration: 1440,
                updatedAt: Self.baseDate.addingTimeInterval(60)
            )
        )

        #expect(await store.recentProgress(limit: 1).map(\.releaseAlias) == [Self.secondAlias])
        #expect(await store.recentProgress(limit: 0).isEmpty)
        #expect(await store.recentProgress(limit: -3).isEmpty)
    }

    @Test("A legacy payload without title and poster still appears in the listing")
    func recentListingAcceptsLegacyPayload() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        // The old single-object slot, written directly, without the new fields.
        let legacy = Self.progress(position: 480, duration: 1440)
        let key = PlaybackProgressStore.storageKey(forReleaseAlias: Self.firstAlias)
        try throwaway.defaults.set(JSONEncoder().encode(legacy), forKey: key)

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        await store.save(
            Self.progress(
                alias: Self.secondAlias,
                position: 200,
                duration: 1440,
                updatedAt: Self.baseDate.addingTimeInterval(60),
                releaseTitle: "Новый релиз"
            )
        )

        let recent = await store.recentProgress(limit: 10)

        #expect(recent.map(\.releaseAlias) == [Self.secondAlias, Self.firstAlias])
        #expect(recent.last == legacy)
        #expect(recent.last?.releaseTitle == nil)
        #expect(recent.last?.posterURL == nil)
        #expect(recent.last?.episodeOrdinal == nil)
    }

    @Test("The listing skips a corrupt slot instead of failing")
    func recentListingSkipsCorruptSlot() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        throwaway.defaults.set(
            Data("}{ this is not json".utf8),
            forKey: PlaybackProgressStore.storageKey(forReleaseAlias: "broken-release")
        )
        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let progress = Self.progress(position: 320, duration: 1440)
        await store.save(progress)

        #expect(await store.recentProgress(limit: 10) == [progress])
    }

    @Test("The resumable listing drops finished episodes before applying the limit")
    func resumableListingFiltersBeforeLimiting() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        // The newest record belongs to a finished episode, so a filter after the limit
        // would answer an almost empty rail.
        await store.save(
            Self.progress(
                alias: Self.firstAlias,
                position: 1430,
                duration: 1440,
                updatedAt: Self.baseDate.addingTimeInterval(120)
            )
        )
        let resumable = Self.progress(
            alias: Self.secondAlias,
            position: 320,
            duration: 1440,
            updatedAt: Self.baseDate
        )
        await store.save(resumable)

        let recent = await store.recentResumableProgress(limit: 1)

        #expect(recent == [resumable])
        // The unfiltered listing still reports the finished episode first.
        #expect(await store.recentProgress(limit: 1).first?.position == 1430)
    }

    @Test("A release whose newest record is finished stays in the rail at its pause")
    func resumableListingKeepsPausedEpisode() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let pausedEpisode = UUID()
        let finishedEpisode = UUID()
        let paused = Self.progress(
            episodeID: pausedEpisode,
            position: 900,
            duration: 1420,
            updatedAt: Self.baseDate,
            releaseTitle: "Первый релиз",
            episodeOrdinal: 1
        )
        await store.save(paused)
        await store.save(
            Self.progress(
                episodeID: finishedEpisode,
                position: 1420,
                duration: 1420,
                updatedAt: Self.baseDate.addingTimeInterval(60),
                episodeOrdinal: 2,
                isFinished: true
            )
        )
        let second = Self.progress(
            alias: Self.secondAlias,
            position: 320,
            duration: 1440,
            updatedAt: Self.baseDate.addingTimeInterval(30)
        )
        await store.save(second)

        let recent = await store.recentResumableProgress(limit: 10)

        // One card per release, and the chosen record is the pause, not the finished episode.
        #expect(recent.map(\.releaseAlias) == [Self.secondAlias, Self.firstAlias])
        #expect(recent.last == paused)
        // The unfiltered listing still reports the finished episode first.
        #expect(await store.recentProgress(limit: 1).first?.episodeID == finishedEpisode)
    }

    private static func progress(
        alias: String = PlaybackProgressListingTests.firstAlias,
        episodeID: UUID = UUID(),
        position: Double,
        duration: Double?,
        updatedAt: Date = PlaybackProgressListingTests.baseDate,
        releaseTitle: String? = nil,
        posterURL: URL? = nil,
        episodeOrdinal: Int? = nil,
        isFinished: Bool = false
    ) -> PlaybackProgress {
        PlaybackProgress(
            releaseAlias: alias,
            episodeID: episodeID,
            position: position,
            duration: duration,
            updatedAt: updatedAt,
            releaseTitle: releaseTitle,
            posterURL: posterURL,
            episodeOrdinal: episodeOrdinal,
            isFinished: isFinished
        )
    }
}
