@testable import AniLibertyKit
import Foundation
import Testing

/// The «Продолжить просмотр» side of ``PlaybackProgressStore``: one card per release, including the
/// shows that were watched to the end, ordered by when each show was last touched.
@Suite("Playback progress watching rail")
struct PlaybackProgressWatchingTests {
    private static let firstAlias = "mezametara-saikyou-soubi"
    private static let secondAlias = "another-release"
    private static let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A release whose last episode is finished keeps its card, exactly once")
    func watchingListingKeepsFinishedRelease() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let finished = Self.progress(
            episodeID: UUID(),
            position: 1420,
            duration: 1420,
            updatedAt: Self.baseDate.addingTimeInterval(60),
            episodeOrdinal: 12,
            isFinished: true
        )
        // Every record of this release is finished: the series was watched to the end.
        await store.save(
            Self.progress(
                episodeID: UUID(),
                position: 1420,
                duration: 1420,
                updatedAt: Self.baseDate,
                episodeOrdinal: 11,
                isFinished: true
            )
        )
        await store.save(finished)

        let watching = await store.recentWatchingProgress(limit: 10)

        // The release has nothing left to resume, so a rail built on resumable records drops it;
        // «Продолжить просмотр» keeps it, with the finished record so the card can say «просмотрено».
        #expect(await store.recentResumableProgress(limit: 10).isEmpty)
        #expect(watching.map(\.releaseAlias) == [Self.firstAlias])
        #expect(watching.first == finished)
        #expect(watching.first?.isFinished == true)
        #expect(await store.recentWatchingProgress(limit: 0).isEmpty)
    }

    @Test("A later touch of another episode places the release, while the pause fills its card")
    func watchingListingSortsByTouch() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let paused = Self.progress(
            episodeID: UUID(),
            position: 900,
            duration: 1420,
            updatedAt: Self.baseDate,
            releaseTitle: "Первый релиз",
            episodeOrdinal: 1
        )
        await store.save(paused)
        // Autoplay moved on to the next episode and wrote its first second: the release was
        // touched an hour after the pause, but the pause is still what «Продолжить» offers.
        await store.save(
            Self.progress(
                episodeID: UUID(),
                position: 0.5,
                duration: 1420,
                updatedAt: Self.baseDate.addingTimeInterval(120),
                episodeOrdinal: 2
            )
        )
        let second = Self.progress(
            alias: Self.secondAlias,
            position: 320,
            duration: 1440,
            updatedAt: Self.baseDate.addingTimeInterval(60)
        )
        await store.save(second)

        let watching = await store.recentWatchingProgress(limit: 10)

        // Ordered by the last touch of each release (+120), not by the record the card shows (+0).
        #expect(watching.map(\.releaseAlias) == [Self.firstAlias, Self.secondAlias])
        #expect(watching.first == paused)
        #expect(watching.last == second)
    }

    @Test("Finished and unfinished releases share one order, by touch")
    func watchingListingMixesFinishedAndPaused() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let thirdAlias = "third-release"
        let finished = Self.progress(
            episodeID: UUID(),
            position: 1420,
            duration: 1420,
            updatedAt: Self.baseDate.addingTimeInterval(60),
            isFinished: true
        )
        await store.save(finished)
        let paused = Self.progress(
            alias: Self.secondAlias,
            position: 320,
            duration: 1440,
            updatedAt: Self.baseDate.addingTimeInterval(120)
        )
        await store.save(paused)
        let oldest = Self.progress(
            alias: thirdAlias,
            position: 640,
            duration: 1440,
            updatedAt: Self.baseDate
        )
        await store.save(oldest)

        let watching = await store.recentWatchingProgress(limit: 10)

        // One rail: the finished release sits between two pauses because that is when it was touched.
        #expect(watching.map(\.releaseAlias) == [Self.secondAlias, Self.firstAlias, thirdAlias])
        #expect(watching.map(\.episodeID) == [paused.episodeID, finished.episodeID, oldest.episodeID])
        // The limit applies to releases, after the per-release choice.
        #expect(await store.recentWatchingProgress(limit: 2).map(\.releaseAlias) == [Self.secondAlias, Self.firstAlias])
    }

    @Test("The newest finished episode does not make a release a finished card")
    func watchingListingPrefersPauseOverFinished() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let paused = Self.progress(
            episodeID: UUID(),
            position: 900,
            duration: 1420,
            updatedAt: Self.baseDate,
            episodeOrdinal: 1
        )
        await store.save(paused)
        await store.save(
            Self.progress(
                episodeID: UUID(),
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

        let watching = await store.recentWatchingProgress(limit: 10)

        // The card shows what is left to watch, so the pause wins over the finished episode…
        #expect(watching.first == paused)
        #expect(watching.first?.isFinished == false)
        // …while the release still stands where its finished episode put it.
        #expect(watching.map(\.releaseAlias) == [Self.firstAlias, Self.secondAlias])
    }

    private static func progress(
        alias: String = PlaybackProgressWatchingTests.firstAlias,
        episodeID: UUID = UUID(),
        position: Double,
        duration: Double?,
        updatedAt: Date = PlaybackProgressWatchingTests.baseDate,
        releaseTitle: String? = nil,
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
            episodeOrdinal: episodeOrdinal,
            isFinished: isFinished
        )
    }
}
