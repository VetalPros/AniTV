import SwiftUI

/// Invisible marker that tells a UI test which episode the player is running.
///
/// Proving that the transport-bar controls and autoplay really change the episode needs a reading of the
/// episode the *player* reports, not of a button that exists. The value carries three facts in one string so a
/// single element read answers the whole question:
///
/// ```
/// episode=3;ended=0;title=Серия 3;segmentEnd=1415.0
/// ```
///
/// `ended` is `1` once the AVPlayer item reached the end and no episode replaced it, which is how the
/// autoplay-off test distinguishes "the player stopped at the end" from "the stream has not ended yet".
/// `segmentEnd` is present only while the playhead is inside a skippable segment: the skip tests read it to
/// prove that a pressed pill moved past the segment and that «Смотреть» did not.
///
/// Like `RefreshProbe`, the element is only built when a test asks for it, so nothing about it reaches a
/// viewer's screen and no production launch passes the argument.
struct PlayerEpisodeProbe: View {
    /// Identifier a test looks the element up by.
    static let identifier = "player.episodeProbe"

    /// Position of the running episode in the release.
    let ordinal: Int
    /// Title the transport bar shows for the running episode.
    let title: String
    /// Whether the item in the player has reached its end.
    let hasReachedEnd: Bool
    /// End of the skippable segment the playhead is inside, when it is inside one.
    let segmentEnd: Double?

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier(Self.identifier)
            .accessibilityValue(Text(verbatim: value))
    }

    /// The whole state as one string, so a test parses once.
    var value: String {
        var value = "episode=\(ordinal);ended=\(hasReachedEnd ? 1 : 0);title=\(title)"
        if let segmentEnd {
            value += ";segmentEnd=\(segmentEnd)"
        }
        return value
    }
}
