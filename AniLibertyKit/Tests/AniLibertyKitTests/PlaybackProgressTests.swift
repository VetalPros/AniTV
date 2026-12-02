@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Playback progress rules")
struct PlaybackProgressTests {
    @Test("A position inside the opening seconds is not resumable")
    func belowThreshold() {
        for position in [0, 1, 5, 14.9] {
            #expect(Self.progress(position: position, duration: 1440).isResumable == false)
        }
    }

    @Test("The lower threshold itself is resumable")
    func thresholdIsInclusive() {
        let position = PlaybackProgress.minimumResumableOffset
        #expect(Self.progress(position: position, duration: 1440).isResumable)
    }

    @Test("The closing seconds are not resumable")
    func nearTheEnd() {
        let duration = 1440.0
        let boundary = duration - PlaybackProgress.minimumRemainingSeconds

        #expect(Self.progress(position: boundary, duration: duration).isResumable)
        #expect(Self.progress(position: boundary + 0.1, duration: duration).isResumable == false)
        #expect(Self.progress(position: duration, duration: duration).isResumable == false)
    }

    @Test("An unknown duration only applies the lower threshold")
    func unknownDuration() {
        #expect(Self.progress(position: 60, duration: nil).isResumable)
        #expect(Self.progress(position: 14.9, duration: nil).isResumable == false)
    }

    @Test("A position past the end is never resumable")
    func pastTheEnd() {
        let progress = Self.progress(position: 2000, duration: 1440)
        #expect(progress.isResumable == false)
        #expect(progress.remainingSeconds == 0)
    }

    @Test("A zero-length episode is never resumable")
    func zeroDuration() {
        #expect(Self.progress(position: 20, duration: 0).isResumable == false)
    }

    @Test("Remaining seconds need a known duration and never go negative")
    func remainingSeconds() {
        #expect(Self.progress(position: 120, duration: 1440).remainingSeconds == 1320)
        #expect(Self.progress(position: 120, duration: nil).remainingSeconds == nil)
        #expect(Self.progress(position: 10, duration: 1440).remainingSeconds == 1430)
    }

    @Test("Coding round trip preserves every field")
    func codableRoundTrip() throws {
        let original = Self.progress(position: 320.5, duration: 1440)
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PlaybackProgress.self, from: encoded)

        #expect(decoded == original)
        #expect(decoded.releaseAlias == original.releaseAlias)
        #expect(decoded.episodeID == original.episodeID)
        #expect(decoded.duration == original.duration)
    }

    @Test("Coding round trip preserves the card metadata")
    func codableRoundTripWithCardMetadata() throws {
        let poster = URL(string: "https://aniliberty.top/storage/releases/posters/10306/poster.webp")
        let original = PlaybackProgress(
            releaseAlias: "magicalexplorer",
            episodeID: UUID(),
            position: 320.5,
            duration: 1440,
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            releaseTitle: "Магический исследователь",
            posterURL: poster,
            episodeOrdinal: 7
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PlaybackProgress.self, from: encoded)

        #expect(decoded == original)
        #expect(decoded.releaseTitle == "Магический исследователь")
        #expect(decoded.posterURL == poster)
        #expect(decoded.episodeOrdinal == 7)
    }

    @Test("A payload without the card metadata still decodes")
    func legacyPayloadWithoutCardMetadata() throws {
        // Exactly the shape the previous version of the kit wrote: five keys, no title,
        // no poster and no episode ordinal.
        let payload = try JSONEncoder().encode(
            LegacyProgress(
                releaseAlias: "mezametara-saikyou-soubi",
                episodeID: UUID(),
                position: 320.5,
                duration: 1440,
                updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
            )
        )

        let decoded = try JSONDecoder().decode(PlaybackProgress.self, from: payload)

        #expect(decoded.releaseAlias == "mezametara-saikyou-soubi")
        #expect(decoded.position == 320.5)
        #expect(decoded.duration == 1440)
        #expect(decoded.releaseTitle == nil)
        #expect(decoded.posterURL == nil)
        #expect(decoded.episodeOrdinal == nil)
        #expect(decoded.isResumable)
    }

    @Test("The card metadata defaults to nil so old call sites keep compiling")
    func cardMetadataDefaults() {
        let progress = PlaybackProgress(
            releaseAlias: "mezametara-saikyou-soubi",
            episodeID: UUID(),
            position: 320,
            duration: 1440
        )

        #expect(progress.releaseTitle == nil)
        #expect(progress.posterURL == nil)
        #expect(progress.episodeOrdinal == nil)
    }

    private static func progress(position: Double, duration: Double?) -> PlaybackProgress {
        PlaybackProgress(
            releaseAlias: "mezametara-saikyou-soubi",
            episodeID: UUID(),
            position: position,
            duration: duration,
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }
}

/// The five-key payload the kit wrote before the card metadata existed.
private struct LegacyProgress: Encodable {
    let releaseAlias: String
    let episodeID: UUID
    let position: Double
    let duration: Double?
    let updatedAt: Date
}
