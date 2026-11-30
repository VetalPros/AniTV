import AniLibertyKit
import AVFoundation
import AVKit
import os
import UIKit

/// Asks the television to switch its refresh rate to the frame rate the video was shot in.
///
/// tvOS never lets an app choose a display mode. `AVDisplayManager.preferredDisplayCriteria` is a *request*:
/// the system honours it only while the owner has «Согласовать частоту кадров» switched on in the Apple TV
/// settings. AVKit would normally fill that request in by itself — `AVPlayerViewController` reads the video
/// track of the item it plays — but AniLiberty streams are MPEG-TS whose playlist carries no `FRAME-RATE`, so
/// there is nothing for AVKit to read, no criteria are ever published, and the television stays at its own
/// rate. That is why this app was the only one on the owner's Apple TV that never switched modes.
///
/// This layer therefore derives the request from the track itself: the measured `nominalFrameRate` is
/// normalised to a broadcast rate by ``FrameRateMatching`` and paired with the track's format description.
/// A rate that does not normalise is not guessed at — the criteria are removed instead, which leaves the
/// screen exactly as the viewer set it. Ownership is exclusive: the player view controller turns AVKit's own
/// automatic matching off, so nothing but this type writes the window's criteria.
@MainActor
final class DisplayMode {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// Where the display manager is read from — `view.window?.avDisplayManager`, asked for on every use
    /// because the window arrives after the player does and is gone again when the player is dismissed.
    private let displayManager: @MainActor () -> AVDisplayManager?

    /// Item the current request belongs to. An answer that comes back after the item was replaced is stale and
    /// must not touch the screen: the newer item's own request would be overwritten by the older one.
    private var item: AVPlayerItem?

    /// Work that reads the video track, cancelled as soon as another item takes over.
    private var loading: Task<Void, Never>?

    /// Creates the layer.
    ///
    /// - Parameter displayManager: Reads the manager of the window that draws the player. Evaluated on every
    ///   use, never captured: a `nil` answer means "no window yet, ask again later".
    init(displayManager: @escaping @MainActor () -> AVDisplayManager?) {
        self.displayManager = displayManager
    }

    /// Asks the display to follow `newItem`'s frame rate.
    ///
    /// Returns immediately: the track is read asynchronously, and whatever the answer is, it is applied only
    /// while `newItem` is still the item this layer follows. Without a window there is nothing to ask, so the
    /// read is not even started — the player calls in again when the window appears.
    ///
    /// - Parameter newItem: The item that is now in the player.
    func apply(item newItem: AVPlayerItem) {
        item = newItem
        loading?.cancel()
        loading = nil
        // No window, no manager, nothing to ask yet: the read would only be thrown away. The player calls in
        // again when the window arrives.
        guard displayManager() != nil else { return }
        loading = Task { [weak self] in
            await self?.requestCriteria(for: newItem)
        }
    }

    /// Removes the request: the window returns to the mode its owner chose.
    ///
    /// Called when the viewer leaves the player, when the setting is switched off and when the controller is
    /// torn down, so «Главная» is never left in a film's mode.
    func clear() {
        item = nil
        loading?.cancel()
        loading = nil
        setCriteria(nil, cause: "cleared")
    }

    /// Reads the video track and publishes the criteria it maps to.
    ///
    /// - Parameter candidate: Item the read was started for; checked by identity after every suspension.
    private func requestCriteria(for candidate: AVPlayerItem) async {
        var measuredRate: Float?
        var format: CMFormatDescription?
        do {
            if let track = try await candidate.asset.loadTracks(withMediaType: .video).first {
                measuredRate = try await track.load(.nominalFrameRate)
                format = try await track.load(.formatDescriptions).first
            }
        } catch {
            // A playlist that cannot be read is the player's failure to report, not this layer's: it simply
            // leaves the display alone, exactly as if no rate had been measured.
            Self.logger.error("Video track unreadable: \(error.localizedDescription, privacy: .public)")
        }
        guard !Task.isCancelled, item === candidate else { return }
        guard let measuredRate, let format else {
            setCriteria(nil, cause: "no video track")
            return
        }
        guard let refreshRate = FrameRateMatching.refreshRate(forNominalFrameRate: measuredRate) else {
            // Outside one percent of every broadcast rate: do not guess, keep the screen as it is.
            Self.logger.info(
                "Measured \(measuredRate, privacy: .public) fps matches no broadcast rate; criteria removed"
            )
            setCriteria(nil, cause: "unmappable rate")
            return
        }
        setCriteria(
            AVDisplayCriteria(refreshRate: refreshRate, formatDescription: format),
            cause: "\(refreshRate) Hz"
        )
    }

    /// Writes the request to the window, and only there.
    ///
    /// - Parameters:
    ///   - criteria: Request to publish, `nil` to take the screen back to its ordinary mode.
    ///   - cause: What the request is, for the log line — never user-facing.
    private func setCriteria(_ criteria: AVDisplayCriteria?, cause: String) {
        guard let manager = displayManager() else {
            Self.logger.debug("No window to ask for a display mode (\(cause, privacy: .public))")
            return
        }
        // Nothing to take back and nothing already asked for: leave the window untouched instead of writing a
        // `nil` that changes nothing but reads like a decision in the log.
        if criteria == nil, manager.preferredDisplayCriteria == nil {
            return
        }
        manager.preferredDisplayCriteria = criteria
        Self.logger.info("Display criteria \(cause, privacy: .public)")
    }
}
