@testable import AniLibertyKit
import Foundation
import Testing

/// The ordered episode list the player keeps for the transport-bar controls and autoplay: the neighbour rule
/// has to be right at both ends, because "previous" on the first episode and "next" on the last must not exist
/// rather than point somewhere.
@Suite("Episode sequence")
struct EpisodeSequenceTests {
    private static func sequence() throws -> EpisodeSequence {
        let release = try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())
        return EpisodeSequence(episodes: release.episodes)
    }

    @Test("The fixture is a sequence of six ordered episodes")
    func fixtureOrder() throws {
        let sequence = try Self.sequence()
        #expect(sequence.episodes.map(\.ordinal) == [1, 2, 3, 4, 5, 6])
    }

    @Test("The first episode has no previous one")
    func firstEpisode() throws {
        let sequence = try Self.sequence()
        let first = try #require(sequence.episodes.first)
        #expect(sequence.previous(before: first.id) == nil)
        #expect(sequence.next(after: first.id)?.ordinal == 2)
    }

    @Test("The last episode has no next one")
    func lastEpisode() throws {
        let sequence = try Self.sequence()
        let last = try #require(sequence.episodes.last)
        #expect(sequence.next(after: last.id) == nil)
        #expect(sequence.previous(before: last.id)?.ordinal == 5)
    }

    @Test("A middle episode has both neighbours")
    func middleEpisode() throws {
        let sequence = try Self.sequence()
        let middle = try #require(sequence.episodes.first { $0.ordinal == 3 })
        #expect(sequence.previous(before: middle.id)?.ordinal == 2)
        #expect(sequence.next(after: middle.id)?.ordinal == 4)
    }

    @Test("An episode from another release is not in the sequence")
    func unknownEpisode() throws {
        let sequence = try Self.sequence()
        let stranger = UUID()
        #expect(sequence.index(of: stranger) == nil)
        #expect(sequence.previous(before: stranger) == nil)
        #expect(sequence.next(after: stranger) == nil)
    }
}
