@testable import AniLibertyKit
import Foundation
import Testing

/// The ▶❚❚ side of ``PlaybackProgressStore``: the viewer decides that an episode is watched, or
/// that it is not, so the record is rewritten without any playback position involved.
@Suite("Playback progress marking")
struct PlaybackProgressMarkingTests {
    private static let firstAlias = "mezametara-saikyou-soubi"
    private static let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Marking an episode finished stores the full position and keeps the card metadata")
    func setEpisodeFinished() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let episode = UUID()
        let otherEpisode = UUID()
        let poster = URL(string: "https://aniliberty.top/storage/releases/posters/9162/poster.webp")
        await store.save(
            PlaybackProgress(
                releaseAlias: Self.firstAlias,
                episodeID: episode,
                position: 300,
                duration: 1440,
                updatedAt: Self.baseDate,
                releaseTitle: "Первый релиз",
                posterURL: poster,
                episodeOrdinal: 3
            )
        )
        await store.save(
            PlaybackProgress(
                releaseAlias: Self.firstAlias,
                episodeID: otherEpisode,
                position: 100,
                duration: 1440,
                updatedAt: Self.baseDate
            )
        )

        let before = Date()
        let marked = try #require(
            await store.setEpisodeFinished(true, forReleaseAlias: Self.firstAlias, episodeID: episode, duration: 1440)
        )

        #expect(marked.isFinished)
        #expect(marked.position == 1440)
        #expect(marked.duration == 1440)
        #expect(marked.updatedAt >= before)
        // The card needs no extra request: what the record already carried survives the change.
        #expect(marked.releaseTitle == "Первый релиз")
        #expect(marked.posterURL == poster)
        #expect(marked.episodeOrdinal == 3)
        #expect(marked.isResumable == false)

        // The record really went to the store, and the other episode is untouched.
        #expect(await store.progress(forReleaseAlias: Self.firstAlias, episodeID: episode) == marked)
        #expect(
            await store.progress(forReleaseAlias: Self.firstAlias, episodeID: otherEpisode)?.position == 100
        )
        // The mark does not erase a pause on another episode: «Продолжить» still offers that one.
        #expect(await store.resumableProgress(forReleaseAlias: Self.firstAlias)?.episodeID == otherEpisode)
    }

    @Test("Removing the mark zeroes the position and the flag, and keeps the metadata")
    func unsetEpisodeFinished() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let episode = UUID()
        let poster = URL(string: "https://aniliberty.top/storage/releases/posters/9162/poster.webp")
        await store.save(
            PlaybackProgress(
                releaseAlias: Self.firstAlias,
                episodeID: episode,
                position: 1440,
                duration: 1440,
                updatedAt: Self.baseDate,
                releaseTitle: "Первый релиз",
                posterURL: poster,
                episodeOrdinal: 3,
                isFinished: true
            )
        )

        let cleared = try #require(
            await store.setEpisodeFinished(false, forReleaseAlias: Self.firstAlias, episodeID: episode, duration: 1440)
        )

        #expect(cleared.isFinished == false)
        #expect(cleared.position == 0)
        #expect(cleared.duration == 1440)
        #expect(cleared.releaseTitle == "Первый релиз")
        #expect(cleared.posterURL == poster)
        #expect(cleared.episodeOrdinal == 3)
        // Position zero is not worth resuming either, but for the ordinary reason.
        #expect(cleared.isResumable == false)
        #expect(await store.progress(forReleaseAlias: Self.firstAlias) == cleared)
    }

    @Test("An episode without a published duration can still be marked finished")
    func setEpisodeFinishedWithoutDuration() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)
        let episode = UUID()
        await store.save(Self.progress(episodeID: episode, position: 100, duration: nil))

        let marked = try #require(
            await store.setEpisodeFinished(true, forReleaseAlias: Self.firstAlias, episodeID: episode, duration: nil)
        )

        // The flag is what the account's `is_watched` maps onto, so a missing duration does not
        // stop the mark; the position simply has nowhere to go.
        #expect(marked.isFinished)
        #expect(marked.duration == nil)
        #expect(marked.position == 0)
        #expect(marked.isResumable == false)
    }

    @Test("A mark for a release without an alias writes nothing")
    func setEpisodeFinishedNeedsAlias() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }

        let store = PlaybackProgressStore(defaults: throwaway.defaults)

        #expect(
            await store.setEpisodeFinished(true, forReleaseAlias: "", episodeID: UUID(), duration: 1440) == nil
        )
        #expect(
            await store.setEpisodeFinished(true, forReleaseAlias: "   ", episodeID: UUID(), duration: 1440) == nil
        )
        #expect(await store.recentProgress(limit: 10).isEmpty)
    }

    private static func progress(
        episodeID: UUID,
        position: Double,
        duration: Double?
    ) -> PlaybackProgress {
        PlaybackProgress(
            releaseAlias: PlaybackProgressMarkingTests.firstAlias,
            episodeID: episodeID,
            position: position,
            duration: duration,
            updatedAt: PlaybackProgressMarkingTests.baseDate
        )
    }
}
