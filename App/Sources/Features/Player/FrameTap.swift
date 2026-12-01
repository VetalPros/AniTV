import AVFoundation

/// The one frame tap this app ever attaches, and the rules that keep it off a dead item.
///
/// `AVPlayerItemVideoOutput` is attached to an `AVPlayerItem` to read the frames the item presents. Two
/// things about it are not optional, both learned from the owner's Apple TV restarting (ADR 0059):
///
/// - a tap on an item that is no longer in the player is not allowed, and taking one off after AVPlayer has
///   detached the item is exactly that — so ``remove()`` must have run *before* the replacement, which is what
///   ``DisplaySafePlayer`` reports;
/// - a tap is a second consumer of the picture, so there is never more than one, and each one is given back
///   as soon as it answered — or as soon as the item it sits on stops being the one in the player.
///
/// Every call is on the main actor, so attaching and removing never interleave with a sampling step.
@MainActor
final class FrameTap {
    /// Pixel format asked of the tap: a copy of a bi-planar frame is enough to read timestamps, and its pixel
    /// data is never touched.
    private static let attributes = CVPixelBufferAttributes(rawAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    ])

    /// Attached tap and the item it belongs to; `nil` when nothing is attached.
    private var attached: (item: AVPlayerItem, output: AVPlayerItemVideoOutput)?

    /// Whether a tap is attached to an item right now.
    var isAttached: Bool {
        attached != nil
    }

    /// Attaches the tap to `item`, unless one is attached already.
    ///
    /// - Parameter item: Item that is in the player; the caller checks that before asking.
    /// - Returns: `true` when the tap is now attached.
    @discardableResult
    func attach(to item: AVPlayerItem) -> Bool {
        guard attached == nil else { return false }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: Self.attributes)
        item.add(output)
        attached = (item, output)
        return true
    }

    /// Presentation time of the frame `item` would show at its playhead, if there is one.
    ///
    /// - Parameter item: Item the tap is attached to.
    /// - Returns: When that frame is shown, or `nil` when the tap is gone, belongs to another item, or has no
    ///   frame for the playhead at this moment.
    func displayTime(of item: AVPlayerItem) -> CMTime? {
        guard let attached, attached.item === item else { return nil }
        let frame = attached.output.pixelBufferAndDisplayTime(forItemTime: item.currentTime())
        guard frame.pixelBuffer != nil, frame.itemTimeForDisplay.isValid else { return nil }
        return frame.itemTimeForDisplay
    }

    /// Takes the tap off, synchronously. Idempotent, and called before an item is replaced.
    func remove() {
        guard let attached else { return }
        self.attached = nil
        attached.item.remove(attached.output)
    }
}
