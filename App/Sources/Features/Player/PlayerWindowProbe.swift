import UIKit

/// Reports every window the player's content moves into.
///
/// `viewDidAppear` fires once, but the window is not a constant for the life of a player: AVKit moves the
/// controller to another window for its own full-screen presentation and back out of it, and the manager of
/// the window left behind keeps the last display request. `UIView.didMoveToWindow()` is the one hook UIKit
/// guarantees on every such move, so a one-point view inside the player's content overlay carries it to the
/// controller.
final class PlayerWindowProbe: UIView {
    /// Called after the probe (and with it the player's content) entered another window, or left one.
    var onWindowChange: ((UIWindow?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?(window)
    }
}
