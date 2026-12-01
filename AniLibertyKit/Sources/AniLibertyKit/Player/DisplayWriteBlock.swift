import Foundation

/// Reasons a display request must not be written to the window at this moment.
///
/// A mode switch is a visible event on the television — the picture goes black from start to end — and the
/// owner's box rebooted when one landed in the middle of an episode change (ADR 0059). Two states are therefore
/// closed to writes, and both can hold at once: the player is replacing its item, and the screen is already
/// switching modes. A set, rather than one flag per reason, is what makes "wait for the replacement, then switch
/// once" expressible: a request made while blocked is not lost, it is asked again when the set is empty.
public struct DisplayWriteBlock: OptionSet, Sendable {
    /// Bits of the set.
    public let rawValue: Int

    /// Creates a set from its bits.
    ///
    /// - Parameter rawValue: Bit mask of the reasons.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The player is between two items: the old one is being detached, the new one is not followed yet.
    public static let replacingItem = DisplayWriteBlock(rawValue: 1 << 0)

    /// The television is switching modes right now; a second request would be a second black picture.
    public static let switchingMode = DisplayWriteBlock(rawValue: 1 << 1)
}
