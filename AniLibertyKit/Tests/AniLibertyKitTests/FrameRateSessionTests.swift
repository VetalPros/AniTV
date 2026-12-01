@testable import AniLibertyKit
import Foundation
import Testing

/// What one playback session remembers about frame rates, and what it lets the player touch.
///
/// The owner's Apple TV rebooted on an episode change with this layer in it (ADR 0059), and the suspect was the
/// frame tap: a second consumer of the picture, attached on every new item, next to a display mode switch. The
/// rules that now bound it are values here — a stream already measured is not measured again, a tap is never
/// attached to an item that is not the player's, and there is never more than one — so they can be stated
/// without a television.
@Suite("Frame-rate session")
struct FrameRateSessionTests {
    /// One episode of a release, in the shape AniLiberty actually serves.
    private static func url(
        _ release: Int,
        _ episode: Int,
        _ quality: String,
        hash: String = "4360"
    ) throws -> URL {
        try #require(
            URL(
                string: "https://cache.libria.fun/videos/media/ts/\(release)/\(episode)/\(quality)/\(hash).m3u8"
                    + "?countryIso=FI&isAuthorized=0"
            )
        )
    }

    @Test("Episodes of one release at one quality share their measured rate")
    func episodesOfOneReleaseShareTheRate() throws {
        var session = FrameRateSession()
        let first = try Self.url(10322, 1, "1080", hash: "aaaaaaaa")
        let second = try Self.url(10322, 2, "1080", hash: "bbbbbbbb")
        #expect(session.measuredRate(forStreamAt: first) == nil)
        session.remember(23.974428, forStreamAt: first)

        // The owner's own suggestion: a release's episodes are cut from the same footage, so the second one
        // must not cost a tap.
        #expect(session.measuredRate(forStreamAt: second) == 23.974428)
        #expect(try session.measuredRate(forStreamAt: Self.url(10322, 3, "1080")) == 23.974428)
    }

    @Test("Another quality or another release is measured on its own")
    func anotherQualityOrReleaseIsNotReused() throws {
        var session = FrameRateSession()
        try session.remember(23.974428, forStreamAt: Self.url(10322, 1, "1080"))

        // Another quality is another encode: an assumption here would put the wrong mode on the screen.
        #expect(try session.measuredRate(forStreamAt: Self.url(10322, 1, "720")) == nil)
        // And a rate is never carried across releases.
        #expect(try session.measuredRate(forStreamAt: Self.url(10308, 1, "1080")) == nil)
    }

    @Test("A URL that is not an AniLiberty playlist keeps its own identity")
    func unknownShapeIsNeverShared() throws {
        var session = FrameRateSession()
        let first = try #require(URL(string: "https://example.test/one.m3u8"))
        let second = try #require(URL(string: "https://example.test/two.m3u8"))
        session.remember(25, forStreamAt: first)
        #expect(session.measuredRate(forStreamAt: first) == 25)
        #expect(session.measuredRate(forStreamAt: second) == nil)
    }

    @Test("The query string does not take part in the identity of a stream")
    func queryDoesNotSplitTheIdentity() throws {
        var session = FrameRateSession()
        let finland = try Self.url(10322, 1, "1080")
        let germany = try #require(
            URL(string: "https://cache.libria.fun/videos/media/ts/10322/1/1080/4360.m3u8?countryIso=DE")
        )
        session.remember(23.974428, forStreamAt: finland)
        #expect(session.measuredRate(forStreamAt: germany) == 23.974428)
    }

    /// The safe mode the owner needs: with «Согласовывать частоту кадров» off, the video pipeline is not
    /// touched at all, which is also how the owner and we can tell the measurement apart from the crash.
    @Test("With the switch off no tap is ever reserved")
    func switchOffNeverTaps() {
        var session = FrameRateSession()
        let switchOff = session.reserveFrameTap(matchesDisplayFrameRate: false, itemIsCurrent: true)
        #expect(switchOff == false)
        #expect(!session.isFrameTapReserved)

        // The switch is stronger than an item that is fine to tap: the caller must not even read the track.
        let staleItem = session.reserveFrameTap(matchesDisplayFrameRate: true, itemIsCurrent: false)
        #expect(staleItem == false)
        #expect(!session.isFrameTapReserved)
    }

    @Test("Only one tap exists at a time")
    func oneTapAtATime() {
        var session = FrameRateSession()
        let first = session.reserveFrameTap(matchesDisplayFrameRate: true, itemIsCurrent: true)
        #expect(first)
        #expect(session.isFrameTapReserved)
        // A second reservation while one is open would be a second consumer of the picture.
        let second = session.reserveFrameTap(matchesDisplayFrameRate: true, itemIsCurrent: true)
        #expect(second == false)

        session.releaseFrameTap()
        #expect(!session.isFrameTapReserved)
        let again = session.reserveFrameTap(matchesDisplayFrameRate: true, itemIsCurrent: true)
        #expect(again)
    }

    /// An item replaced mid-measurement: the caller gives the tap back (it has already taken it off the item,
    /// before AVPlayer detached it) and the display is not written until the new item is followed.
    @Test("An item replaced mid-measurement frees the tap and holds the write")
    func replacementFreesTheTapAndHoldsTheWrite() {
        var session = FrameRateSession()
        let reserved = session.reserveFrameTap(matchesDisplayFrameRate: true, itemIsCurrent: true)
        #expect(reserved)
        session.releaseFrameTap()
        #expect(!session.isFrameTapReserved)

        #expect(
            DisplayModeDecision.make(
                frameRate: 23.974428,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: false,
                blockedBy: .replacingItem
            ) == .none
        )
        // Nor is the request taken back in that moment: the withdraw would be a second switch of its own.
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: false,
                blockedBy: .replacingItem
            ) == .none
        )
    }

    @Test("Rates that are not rates are not remembered")
    func unusableRatesAreNotRemembered() throws {
        var session = FrameRateSession()
        let url = try Self.url(10322, 1, "1080")
        for rate: Float in [0, -1, .nan, .infinity] {
            session.remember(rate, forStreamAt: url)
            #expect(session.measuredRate(forStreamAt: url) == nil)
        }
    }
}
