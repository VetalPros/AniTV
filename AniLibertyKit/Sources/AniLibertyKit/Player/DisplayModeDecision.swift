import Foundation

/// What the player is allowed to do with the window's display criteria, given what it measured.
///
/// tvOS has no API to set a display mode: `AVDisplayManager.preferredDisplayCriteria` is a *request*, and
/// whether the television honours it is the owner's business (`isDisplayCriteriaMatchingEnabled`). The
/// answers this app can give are decided here, once, away from AVKit, so they can be stated in tests: ask for
/// a broadcast rate, take the request back, or write nothing at all.
///
/// The decision never guesses. A stream whose video track cannot be read, or whose measured rate belongs to no
/// broadcast family, produces no request — the screen stays exactly as its owner set it. What it also never
/// does is *flinch*: while a new episode is still being measured, the screen keeps the request it already has
/// instead of dropping it and being asked again a second later — that is two black flashes for one switch.
public enum DisplayModeDecision: Equatable, Sendable {
    /// Ask the display for this refresh rate. The caller pairs it with the video track's format description:
    /// the two together are what `AVDisplayCriteria` describes.
    case ask(refreshRate: Float)
    /// Take this app's request back, so the screen returns to the mode its owner chose.
    case withdraw
    /// Write nothing and leave the screen exactly as it is.
    case none

    /// Decides from the measurement, the viewer's switch and what is already on the screen.
    ///
    /// - Parameters:
    ///   - frameRate: Rate measured from the video itself — nominal, from the frame length, or from the
    ///     presented frames — or `nil` when nothing has been measured yet.
    ///   - matchesDisplayFrameRate: The app's «Согласовывать частоту кадров» switch.
    ///   - hasRequest: Whether this app has already asked the window for a mode.
    ///   - isMeasuring: Whether a new item is still being read. Until it answers, the standing request is the
    ///     best thing on the screen: dropping it would switch the television back and then forward again.
    ///   - blockedBy: Why the window must not be written right now — an item being replaced, a switch already
    ///     running. Anything but an empty set answers ``none``: the caller asks again once the block is gone,
    ///     which is one switch instead of two, and never a write in the middle of a replacement.
    /// - Returns: What to write to `AVDisplayManager.preferredDisplayCriteria`.
    public static func make(
        frameRate: Float?,
        matchesDisplayFrameRate: Bool,
        hasRequest: Bool,
        isMeasuring: Bool,
        blockedBy: DisplayWriteBlock = []
    ) -> DisplayModeDecision {
        guard blockedBy.isEmpty else { return .none }
        guard matchesDisplayFrameRate else {
            // The viewer said no. Nothing new is asked for, and a request made before the switch was flipped
            // is taken back — otherwise the switch would only take effect from the next episode.
            return hasRequest ? .withdraw : .none
        }
        if isMeasuring {
            return .none
        }
        guard let frameRate,
              let refreshRate = FrameRateMatching.refreshRate(forNominalFrameRate: frameRate)
        else {
            // No video track, or a rate outside every broadcast family: never guess at one, and never leave a
            // previous episode's request behind on the screen.
            return .withdraw
        }
        return .ask(refreshRate: refreshRate)
    }
}
