import AVFoundation

/// `AVPlayer` that says when it is about to replace its item, so the display layer can stop reading the old one
/// first.
///
/// KVO on `currentItem` is delivered *after* the replacement, which is too late: the read of the old item must
/// stop before its track goes away (ADR 0059). `replaceCurrentItem(with:)` is the only synchronous point before
/// the old item goes, so it is where the notification from this small subclass comes from.
///
/// The app replaces items on the main actor, which is what lets the handler touch main-actor state. A call from
/// anywhere else is not dropped — dropping it would leave the read on an item about to be detached — it is run
/// on the main thread before the replacement.
final class DisplaySafePlayer: AVPlayer {
    /// Called synchronously, immediately before the current item is replaced.
    var willReplaceCurrentItem: (@MainActor () -> Void)?

    override func replaceCurrentItem(with item: AVPlayerItem?) {
        Self.onMainThread { willReplaceCurrentItem?() }
        super.replaceCurrentItem(with: item)
    }

    /// Runs `work` on the main thread and waits for it.
    ///
    /// - Parameter work: Main-actor work that must finish before the replacement starts.
    private nonisolated static func onMainThread(_ work: @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(work)
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated(work)
            }
        }
    }
}
