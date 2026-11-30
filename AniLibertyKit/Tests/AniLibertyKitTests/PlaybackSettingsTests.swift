@testable import AniLibertyKit
import Foundation
import Testing

/// The switches behind «Автоматически пропускать опенинги/эндинги» and «Автоматически включать следующую
/// серию». Off by default is the promise that matters for the skips: nobody should lose a piece of an episode
/// to a setting they never touched. Autoplay is the other way round, and its default is asserted here too.
@Suite("Playback settings")
struct PlaybackSettingsTests {
    private func store() throws -> PlaybackSettingsStore {
        let suite = try #require(UserDefaults(suiteName: "tv.anitv.tests.settings.\(UUID().uuidString)"))
        return PlaybackSettingsStore(defaults: suite)
    }

    @Test("A fresh install skips nothing and continues to the next episode")
    func defaults() async throws {
        #expect(try await store().load() == .defaults)
        #expect(PlaybackSettings.defaults.skipsOpenings == false)
        #expect(PlaybackSettings.defaults.skipsEndings == false)
        #expect(PlaybackSettings.defaults.autoplaysNextEpisode)
    }

    @Test("Switches survive a round trip")
    func roundTrip() async throws {
        let store = try store()
        await store.save(PlaybackSettings(skipsOpenings: true, skipsEndings: false))
        #expect(await store.load() == PlaybackSettings(skipsOpenings: true, skipsEndings: false))

        await store.save(PlaybackSettings(skipsOpenings: false, skipsEndings: true))
        #expect(await store.load() == PlaybackSettings(skipsOpenings: false, skipsEndings: true))
    }

    @Test("The two switches are independent")
    func independence() async throws {
        let store = try store()
        await store.save(PlaybackSettings(skipsOpenings: true, skipsEndings: false))
        #expect(await store.load().skipsOpenings)
        #expect(await store.load().skipsEndings == false)
    }

    @Test("A different domain starts from the defaults")
    func separateDomains() async throws {
        let first = try store()
        await first.save(PlaybackSettings(skipsOpenings: true, skipsEndings: true))
        #expect(try await store().load() == .defaults)
    }

    @Test("Autoplay can be turned off and the defaults turn it back on")
    func autoplayRoundTrip() async throws {
        let store = try store()
        await store.save(
            PlaybackSettings(skipsOpenings: false, skipsEndings: false, autoplaysNextEpisode: false)
        )
        #expect(await store.load().autoplaysNextEpisode == false)

        // What `-uiTestingResetSettings` writes: the shipped value, not "whatever the key held".
        await store.save(.defaults)
        #expect(await store.load().autoplaysNextEpisode)
    }

    @Test("Frame-rate matching ships on")
    func frameRateMatchingDefault() async throws {
        #expect(PlaybackSettings.defaults.matchesDisplayFrameRate)
        #expect(try await store().load().matchesDisplayFrameRate)
    }

    @Test("Frame-rate matching survives a round trip")
    func frameRateMatchingRoundTrip() async throws {
        let store = try store()
        await store.save(
            PlaybackSettings(skipsOpenings: false, skipsEndings: false, matchesDisplayFrameRate: false)
        )
        #expect(await store.load().matchesDisplayFrameRate == false)

        await store.save(PlaybackSettings(skipsOpenings: false, skipsEndings: false))
        #expect(await store.load().matchesDisplayFrameRate)
    }

    @Test("A domain that never wrote the frame-rate key reads as on")
    func frameRateMatchingMissingKey() async throws {
        let suite = try #require(UserDefaults(suiteName: "tv.anitv.tests.settings.\(UUID().uuidString)"))
        #expect(suite.object(forKey: PlaybackSettingsStore.Key.matchesDisplayFrameRate) == nil)
        // `bool(forKey:)` answers `false` for a missing key, which is the bug this load path exists to avoid.
        #expect(suite.bool(forKey: PlaybackSettingsStore.Key.matchesDisplayFrameRate) == false)
        #expect(await PlaybackSettingsStore(defaults: suite).load().matchesDisplayFrameRate)
    }

    @Test("Turning frame-rate matching off leaves the other three switches alone")
    func frameRateMatchingIndependence() async throws {
        let store = try store()
        await store.save(
            PlaybackSettings(
                skipsOpenings: true,
                skipsEndings: true,
                autoplaysNextEpisode: false,
                matchesDisplayFrameRate: false
            )
        )
        let off = await store.load()
        #expect(off.skipsOpenings)
        #expect(off.skipsEndings)
        #expect(off.autoplaysNextEpisode == false)
        #expect(off.matchesDisplayFrameRate == false)

        await store.save(
            PlaybackSettings(
                skipsOpenings: false,
                skipsEndings: false,
                autoplaysNextEpisode: false,
                matchesDisplayFrameRate: true
            )
        )
        let on = await store.load()
        #expect(on.skipsOpenings == false)
        #expect(on.skipsEndings == false)
        #expect(on.autoplaysNextEpisode == false)
        #expect(on.matchesDisplayFrameRate)
    }
}
