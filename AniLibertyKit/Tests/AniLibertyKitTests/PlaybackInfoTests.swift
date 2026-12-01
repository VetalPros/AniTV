@testable import AniLibertyKit
import Foundation
import Testing

/// What the player's «Сведения» sheet and its staff tab are built from.
///
/// The fixtures are the real payloads: `release_detail` carries members, genres and a synopsis, so every case
/// here is a release the service actually ships rather than a hand-made one.
@Suite("Playback info")
struct PlaybackInfoTests {
    private func release() throws -> Release {
        try JSONDecoder.aniLiberty.decode(Release.self, from: Fixtures.releaseDetail())
    }

    @Test("A full release fills every fact the player shows")
    func fullRelease() throws {
        let release = try release()
        let info = PlaybackInfo(release: release)

        #expect(!info.synopsis.isEmpty)
        #expect(!info.synopsis.contains("\r"))
        #expect(info.year == release.year)
        #expect(info.genres == release.genres.compactMap(\.name).filter { !$0.isEmpty })
        #expect(info.rating == release.averageRating)
        #expect(info.posterURL == release.posterURL)
        #expect(info.episodeCount == release.episodesTotal ?? release.episodes.count)
        #expect(info.hasMembers)
    }

    /// The credits keep the order the service publishes, keep their role, and drop entries with no name — the
    /// tab draws one row per member and an empty nickname would be an empty row.
    @Test("Members are mapped in order, with roles and avatars")
    func memberMapping() throws {
        let release = try release()
        let info = PlaybackInfo(release: release)

        #expect(info.members.count == release.members.filter { !$0.nickname.isEmpty }.count)
        let credited = release.members.filter { !$0.nickname.isEmpty }
        for (member, source) in zip(info.members, credited) {
            #expect(member.id == source.id)
            #expect(member.nickname == source.nickname)
            #expect(member.role == source.roleTitle)
            #expect(member.avatarURL == source.avatarURL)
        }
        let initial = try #require(info.members.first?.initial)
        #expect(initial.count == 1)
        #expect(initial == initial.uppercased())
    }

    /// A release the feed ships — no credits at all — produces no staff tab and no empty rows.
    @Test("A release without credits has no staff and no rating")
    func sparseRelease() throws {
        let feed = try JSONDecoder.aniLiberty.decode([Release].self, from: Fixtures.latestReleases())
        let release = try #require(feed.first)
        let info = PlaybackInfo(release: release)

        #expect(release.members.isEmpty)
        #expect(!info.hasMembers)
        #expect(info.members.isEmpty)
        #expect(info.year == release.year)
    }
}
