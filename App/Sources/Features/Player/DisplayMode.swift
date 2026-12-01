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
/// This type decides *what* to ask for and *when*; ``FrameRateReader`` measures, ``DisplayWriter`` writes.
/// What it must get right is *when* — the reasons the first version of it never switched once:
///
/// - an HLS media playlist has no track until it has been parsed, and playback starts before that parse
///   finishes, so a single read right after `viewDidAppear` answers "no video track" on a stream that is fine
///   about two seconds later;
/// - the window is not a constant: the player can be moved to another window (AVKit does that for its own
///   full-screen presentation) and `viewDidAppear` fires only once.
///
/// A rate that does not normalise is not guessed at — the criteria are removed instead, which leaves the
/// screen exactly as the viewer set it. Ownership is exclusive: the player view controller turns AVKit's own
/// automatic matching off, so nothing but this layer writes the window's criteria.
///
/// ## What the second version had to stop doing (ADR 0059)
///
/// On the owner's Apple TV the box restarted on *every* episode change and sometimes on a quality change, with
/// the frame tap and a display mode switch landing together. Measurement is therefore rationed (see
/// ``FrameRateReader``), and display writes are serialized here: while an item is being replaced or the
/// television is already switching, the question is deferred (``DisplayWriteBlock``) and asked once when the
/// road is clear — so one episode change is never two switches, and never a switch inside a replacement.
///
/// Every step is logged under subsystem `tv.anitv.client`, category `DisplayMode`, because the only proof of a
/// mode switch is the television itself (`AVDisplayManagerModeSwitchStart/EndNotification`).
@MainActor
final class DisplayMode {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How long a replacement may hold the display writes when no new item follows it.
    ///
    /// The hold is released by the next item being followed; this is the fallback for a replacement that ends
    /// in no item at all, so a lost hold cannot silence the layer for the rest of the session.
    private static let replacementHoldTimeout = Duration.seconds(2)

    /// How long a mode switch may hold the display writes when its end notification never arrives.
    private static let switchHoldTimeout = Duration.seconds(10)

    /// Writes the window's criteria, and reads them back.
    private let writer: DisplayWriter

    /// Measures the item in the player, and is the only thing here that touches the video pipeline.
    private let reader = FrameRateReader()

    /// Player whose item is followed. Weak: this layer never extends the player's life.
    private weak var player: AVPlayer?

    /// Item the current request belongs to. An answer that comes back after the item was replaced is stale and
    /// must not touch the screen: the newer item's own request would be overwritten by the older one.
    private var item: AVPlayerItem?

    /// Latest usable measurement of that item: the rate and the format description it belongs to.
    private var measurement: (rate: Float, format: CMFormatDescription)?

    /// Whether the viewer lets the display follow the video's frame rate («Настройки»).
    private var matchesFrameRate = true

    /// What keeps the screen from being written right now.
    private var blocks: DisplayWriteBlock = []

    /// What was asked while ``blocks`` was not empty, so the question is repeated once it is.
    private var deferredReason: String?

    /// Work that lets the screen be written again after a replacement that no new item followed.
    private var replacementHold: Task<Void, Never>?

    /// Work that lets the screen be written again after a mode switch whose end never came.
    private var switchHold: Task<Void, Never>?

    /// Creates the layer.
    ///
    /// - Parameter window: Reads the window that draws the player. Evaluated on every use, never captured.
    init(window: @escaping @MainActor () -> UIWindow?) {
        writer = DisplayWriter(window: window)
        reader.onMeasured = { [weak self] rate, format, source, attempt in
            self?.measured(rate: rate, format: format, source: source, attempt: attempt)
        }
        reader.onNoTrack = { [weak self] in
            self?.update(reason: "no video track")
        }
    }

    // MARK: - Request

    /// Asks the display to follow `newItem`'s frame rate.
    ///
    /// Returns immediately: the track is read asynchronously, and whatever the answer is, it is applied only
    /// while `newItem` is still the item this layer follows. Asking again for the item already followed only
    /// repairs a request the screen dropped; it never starts a second read.
    ///
    /// The rate already on the screen is deliberately **kept** while the new item is measured. The owner's
    /// Apple TV showed what dropping it costs: an episode change withdrew the request, the television switched
    /// back to its own mode, and one second later it was asked for 24 Hz again — two black flashes for one
    /// change. Episodes of a release share a rate, so keeping the standing request is both cheaper and right.
    ///
    /// With the viewer's switch off this method reads nothing, taps nothing and writes nothing for the item.
    ///
    /// - Parameters:
    ///   - newItem: The item that is now in the player.
    ///   - player: The player it is in, which is what "still current" is checked against.
    func apply(item newItem: AVPlayerItem, in player: AVPlayer) {
        self.player = player
        guard item !== newItem else {
            writer.reassertIfLost(reason: "same item asked for again")
            return
        }
        item = newItem
        measurement = nil
        blocks.remove(.replacingItem)
        replacementHold?.cancel()
        replacementHold = nil
        guard matchesFrameRate else {
            reader.stop()
            Self.logger.info("Frame-rate matching is off: the new item is not read and its frames are not tapped")
            update(reason: "frame-rate matching is off")
            return
        }
        reader.follow(newItem, in: player)
        releaseDeferredWrite()
    }

    /// Takes the frame tap off before the player detaches the item it sits on.
    ///
    /// Called from ``DisplaySafePlayer`` synchronously, inside `replaceCurrentItem(with:)` and before the
    /// replacement happens. That order is the whole point: a tap removed after the item is gone is a tap on an
    /// item that is no longer the player's, which is both unsupported and — on the owner's Apple TV — a reboot.
    ///
    /// The screen is not written until the new item is followed, so a mode switch can never land in the middle
    /// of a replacement.
    func itemWillBeReplaced() {
        blocks.insert(.replacingItem)
        reader.stop()
        Self.logger.info("Item is being replaced: the frame tap is off and the screen is left alone until it is")
        replacementHold?.cancel()
        replacementHold = Task { [weak self] in
            try? await Task.sleep(for: Self.replacementHoldTimeout)
            guard !Task.isCancelled, let self else { return }
            blocks.remove(.replacingItem)
            releaseDeferredWrite()
        }
    }

    /// Mirrors the viewer's switch and re-evaluates the request when it changed.
    ///
    /// Turning it off is the safe mode and takes effect at once: whatever was being read is cancelled and its
    /// tap taken off, and no new item is measured while the switch stays off.
    ///
    /// - Parameter matches: Whether «Согласовывать частоту кадров» is on in «Настройки».
    func setMatchesFrameRate(_ matches: Bool) {
        guard matches != matchesFrameRate else { return }
        matchesFrameRate = matches
        reader.setMatchesFrameRate(matches)
        if !matches {
            measurement = nil
        }
        Self.logger.info("Viewer put the frame-rate switch \(matches ? "on" : "off", privacy: .public)")
        update(reason: matches ? "switch on" : "switch off")
        // Switched on for the item already in the player: measure it now instead of at the next episode.
        if matches, !reader.isReading, let item, let player, player.currentItem === item {
            reader.follow(item, in: player)
        }
    }

    /// Called whenever the player may have moved to another window — AVKit's full-screen presentation, and
    /// the way back out of it.
    ///
    /// Only a real move re-publishes the request; a layout pass in the same window only checks that the
    /// request is still there.
    func windowDidChange() {
        guard writer.noteWindow() else {
            writer.reassertIfLost(reason: "window re-check")
            return
        }
        Self.logger.info("Player moved to another window; re-publishing the request")
        update(reason: "window changed")
    }

    /// Re-evaluates the request without a move — playback started, or an item became ready.
    ///
    /// - Parameter reason: What triggered it, for the log line.
    func reassert(reason: String) {
        update(reason: reason)
    }

    /// Removes the request: the window returns to the mode its owner chose.
    ///
    /// Called when the viewer leaves the player, when the setting is switched off and when the controller is
    /// torn down, so «Главная» is never left in a film's mode. Everything asynchronous is cancelled and the
    /// frame tap is off when this returns: no work of this layer may outlive the player.
    ///
    /// - Parameter reason: What took the request back, for the log line.
    func clear(reason: String = "cleared") {
        item = nil
        measurement = nil
        reader.stop()
        writer.stopVerifying()
        replacementHold?.cancel()
        replacementHold = nil
        switchHold?.cancel()
        switchHold = nil
        blocks = []
        deferredReason = nil
        update(reason: reason)
    }

    /// Notes the screen's own report that it is switching modes.
    ///
    /// These notifications describe the television, not this app: they are the only proof that a request was
    /// honoured, and the picture is black from start to end. Nothing else is written while one runs — a second
    /// request in the middle of a switch is a second black picture.
    ///
    /// - Parameter began: Whether the switch started (`true`) or completed (`false`).
    func noteDisplayModeSwitch(began: Bool) {
        if began {
            Self.logger.info("Display mode switch started: the picture is black until it ends")
            blocks.insert(.switchingMode)
            switchHold?.cancel()
            switchHold = Task { [weak self] in
                try? await Task.sleep(for: Self.switchHoldTimeout)
                guard !Task.isCancelled, let self else { return }
                blocks.remove(.switchingMode)
                releaseDeferredWrite()
            }
        } else {
            Self.logger.info("Display mode switch ended")
            switchHold?.cancel()
            switchHold = nil
            blocks.remove(.switchingMode)
            writer.verifyLater()
            releaseDeferredWrite()
        }
    }

    // MARK: - Decision

    /// Decides once and writes once, unless the screen is closed to writes right now.
    ///
    /// - Parameter reason: What led here, for the log line — never user-facing.
    private func update(reason: String) {
        let decision = DisplayModeDecision.make(
            frameRate: measurement?.rate,
            matchesDisplayFrameRate: matchesFrameRate,
            hasRequest: writer.holdsRequest,
            isMeasuring: reader.isReading,
            blockedBy: blocks
        )
        switch decision {
        case let .ask(refreshRate):
            guard let format = measurement?.format else {
                Self.logger.info(
                    "\(refreshRate, privacy: .public) Hz deferred (\(reason, privacy: .public)): no format yet"
                )
                return
            }
            if !writer.ask(rate: refreshRate, format: format, reason: reason) {
                deferredReason = reason
            }
        case .withdraw:
            writer.withdraw(reason: reason)
        case .none:
            guard blocks.isEmpty else {
                // Asked at a moment the screen must not be written: the question is repeated when it may be.
                deferredReason = reason
                return
            }
            Self.logger.debug(
                "Nothing written (\(reason, privacy: .public)): matching is off and nothing was asked for"
            )
        }
    }

    /// Asks the screen again, when the reason it was held back was a block that is now gone.
    private func releaseDeferredWrite() {
        guard blocks.isEmpty, let reason = deferredReason else { return }
        deferredReason = nil
        update(reason: reason)
    }

    /// Publishes a measurement.
    ///
    /// - Parameters:
    ///   - rate: Frames per second measured from the video.
    ///   - format: Format description of the video track it was measured on.
    ///   - source: Where the rate came from, for the log line.
    ///   - attempt: Which read produced it, for the log line.
    private func measured(rate: Float, format: CMFormatDescription, source: String, attempt: Int) {
        guard matchesFrameRate else { return }
        measurement = (rate, format)
        update(reason: "measured at attempt \(attempt) from \(source)")
    }
}
