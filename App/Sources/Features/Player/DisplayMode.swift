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
/// This layer therefore derives the request from the stream itself: the rate measured from the video's own
/// frames (see ``ItemFrameRate`` — the asset of an HLS media playlist exposes no tracks at all, and the
/// item's track reports neither a nominal rate nor a frame length) is normalised to a broadcast rate by
/// ``FrameRateMatching`` and paired with the track's format description.
/// What it must get right is *when* — the reasons the first version of it never switched once:
///
/// - an HLS media playlist has no track until it has been parsed, and playback starts before that parse
///   finishes, so a single read right after `viewDidAppear` answers "no video track" on a stream that is fine
///   about two seconds later. The track is read again every ``trackRetryDelay`` until it appears;
/// - the window is not a constant: the player can be moved to another window (AVKit does that for its own
///   full-screen presentation) and `viewDidAppear` fires only once. The request is re-published whenever the
///   window changes, and read back shortly afterwards to catch a manager that dropped it.
///
/// A rate that does not normalise is not guessed at — the criteria are removed instead, which leaves the
/// screen exactly as the viewer set it. Ownership is exclusive: the player view controller turns AVKit's own
/// automatic matching off, so nothing but this type writes the window's criteria.
///
/// Every step is logged under subsystem `tv.anitv.client`, category `DisplayMode`, because the only proof of a
/// mode switch is the television itself (`AVDisplayManagerModeSwitchStart/EndNotification`).
@MainActor
final class DisplayMode {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// How often the video track is read before the stream is called trackless.
    ///
    /// Six seconds: long enough for a slow start on a busy network, short enough not to keep a task alive for a
    /// stream that will never report a rate. The read is cheap and writes nothing until it succeeds.
    private static let trackAttempts = 24

    /// Time between two track reads.
    private static let trackRetryDelay = Duration.milliseconds(250)

    /// Total time spent trying to measure a new item before the screen is left alone.
    ///
    /// A stream that never renders must not keep a task alive, and a request that cannot be re-made must not
    /// hold a measurement in flight forever.
    private static let measureTimeout = Duration.seconds(20)

    /// Time between writing the request and reading the display manager back.
    private static let verifyDelay = Duration.milliseconds(800)

    /// How many times a request that vanished from the manager is written again, so a fight with AVKit cannot
    /// turn into a black screen on every layout pass.
    private static let rewriteLimit = 2

    /// Reads the window that draws the player. Evaluated on every use, never captured: a `nil` answer means
    /// "no window yet", and the player calls in again when one appears.
    private let window: @MainActor () -> UIWindow?

    /// Item the current request belongs to. An answer that comes back after the item was replaced is stale and
    /// must not touch the screen: the newer item's own request would be overwritten by the older one.
    private var item: AVPlayerItem?

    /// Latest usable measurement of that item: the rate and the format description it belongs to.
    private var measurement: (rate: Float, format: CMFormatDescription)?

    /// Whether the viewer lets the display follow the video's frame rate («Настройки»).
    private var matchesFrameRate = true

    /// Rate this layer asks the screen for, `nil` when it asks for nothing.
    private var requestedRate: Float?

    /// Window ``windowDidChange()`` saw last, so a move to another window is told apart from a layout pass.
    private var seenWindow: ObjectIdentifier?

    /// Manager written to last. Weak: it belongs to a window, and leaving the player must still take the
    /// request back when the window is already on its way out.
    private weak var lastManager: AVDisplayManager?

    /// Work that reads the video track, cancelled as soon as another item takes over.
    private var resolution: Task<Void, Never>?

    /// Work that reads the display manager back after a write.
    private var verification: Task<Void, Never>?

    /// How many times the request was written again after it vanished.
    private var rewrites = 0

    /// Creates the layer.
    ///
    /// - Parameter window: Reads the window that draws the player. Evaluated on every use, never captured.
    init(window: @escaping @MainActor () -> UIWindow?) {
        self.window = window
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
    /// - Parameter newItem: The item that is now in the player.
    func apply(item newItem: AVPlayerItem) {
        guard item !== newItem else {
            reassertIfLost(reason: "same item asked for again")
            return
        }
        item = newItem
        measurement = nil
        rewrites = 0
        resolution?.cancel()
        Self.logger.info("Following a new item; reading its video track")
        resolution = Task { [weak self] in
            await self?.readTrack(of: newItem)
        }
    }

    /// Mirrors the viewer's switch and re-evaluates the request when it changed.
    ///
    /// - Parameter matches: Whether «Согласовывать частоту кадров» is on in «Настройки».
    func setMatchesFrameRate(_ matches: Bool) {
        guard matches != matchesFrameRate else { return }
        matchesFrameRate = matches
        rewrites = 0
        Self.logger.info("Viewer put the frame-rate switch \(matches ? "on" : "off", privacy: .public)")
        update(reason: matches ? "switch on" : "switch off")
    }

    /// Called whenever the player may have moved to another window — AVKit's full-screen presentation, and
    /// the way back out of it.
    ///
    /// Only a real move re-publishes the request; a layout pass in the same window only checks that the
    /// request is still there.
    func windowDidChange() {
        guard let window = window() else { return }
        let identifier = ObjectIdentifier(window)
        guard identifier != seenWindow else {
            reassertIfLost(reason: "window re-check")
            return
        }
        seenWindow = identifier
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
    /// torn down, so «Главная» is never left in a film's mode.
    ///
    /// - Parameter reason: What took the request back, for the log line.
    func clear(reason: String = "cleared") {
        item = nil
        measurement = nil
        resolution?.cancel()
        resolution = nil
        verification?.cancel()
        verification = nil
        update(reason: reason)
    }

    /// Notes the screen's own report that it is switching modes.
    ///
    /// These notifications describe the television, not this app: they are the only proof that a request was
    /// honoured, and the picture is black from start to end.
    /// - Parameter began: Whether the switch started (`true`) or completed (`false`).
    func noteDisplayModeSwitch(began: Bool) {
        if began {
            Self.logger.info("Display mode switch started: the picture is black until it ends")
        } else {
            Self.logger.info("Display mode switch ended")
            scheduleVerification()
        }
    }

    // MARK: - Decision

    /// Decides once and writes once.
    ///
    /// - Parameter reason: What led here, for the log line — never user-facing.
    private func update(reason: String) {
        let held = currentManager()?.preferredDisplayCriteria != nil
        let decision = DisplayModeDecision.make(
            frameRate: measurement?.rate,
            matchesDisplayFrameRate: matchesFrameRate,
            hasRequest: requestedRate != nil || held,
            isMeasuring: resolution != nil
        )
        switch decision {
        case let .ask(refreshRate):
            publish(refreshRate: refreshRate, reason: reason)
        case .withdraw:
            withdraw(reason: reason)
        case .none:
            Self.logger.debug(
                "Nothing written (\(reason, privacy: .public)): matching is off and nothing was asked for"
            )
        }
    }

    /// Writes the request to the window, and only there.
    ///
    /// - Parameters:
    ///   - refreshRate: Broadcast rate to ask for.
    ///   - reason: What led here, for the log line.
    private func publish(refreshRate: Float, reason: String) {
        guard let format = measurement?.format else {
            Self.logger.info(
                "\(refreshRate, privacy: .public) Hz deferred (\(reason, privacy: .public)): no format description"
            )
            return
        }
        guard let window = window() else {
            Self.logger.info(
                "\(refreshRate, privacy: .public) Hz deferred (\(reason, privacy: .public)): no window yet"
            )
            return
        }
        seenWindow = ObjectIdentifier(window)
        let manager = window.avDisplayManager
        // The same request already standing on the same screen: writing it again would only make the system
        // re-evaluate a mode switch for nothing.
        if lastManager === manager, requestedRate == refreshRate, manager.preferredDisplayCriteria != nil {
            Self.logger.debug("The screen already holds the request (\(reason, privacy: .public))")
            return
        }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: refreshRate, formatDescription: format)
        requestedRate = refreshRate
        lastManager = manager
        // Reading straight back is the cheapest proof that the assignment was accepted at all: the manager
        // stores criteria by copy, and a criteria it refuses leaves nothing behind.
        Self.logger.info(
            """
            Asked for \(refreshRate, privacy: .public) Hz (\(reason, privacy: .public)): \
            held=\(manager.preferredDisplayCriteria != nil, privacy: .public) \
            enabled=\(manager.isDisplayCriteriaMatchingEnabled, privacy: .public) \
            switching=\(manager.isDisplayModeSwitchInProgress, privacy: .public)
            """
        )
        scheduleVerification()
    }

    /// Takes the request back, so the screen returns to the mode its owner chose.
    ///
    /// - Parameter reason: What led here, for the log line.
    private func withdraw(reason: String) {
        guard let manager = currentManager() else {
            requestedRate = nil
            Self.logger.info("Request withdrawn (\(reason, privacy: .public)): there is no window to ask")
            return
        }
        let wasHeld = manager.preferredDisplayCriteria != nil
        if wasHeld {
            manager.preferredDisplayCriteria = nil
        }
        requestedRate = nil
        lastManager = manager
        Self.logger.info(
            """
            Request withdrawn (\(reason, privacy: .public)): \
            wasHeld=\(wasHeld, privacy: .public) \
            heldNow=\(manager.preferredDisplayCriteria != nil, privacy: .public)
            """
        )
    }

    /// Manager to write to: the current window's, or the one written to last when the window has gone.
    private func currentManager() -> AVDisplayManager? {
        window()?.avDisplayManager ?? lastManager
    }

    // MARK: - Measurement

    /// Reads the video track, retrying while the stream has none to give, then publishes what it measured.
    ///
    /// Retrying is not politeness: an HLS media playlist has no track at all until it has been parsed, and the
    /// first read — the one the player makes from `viewDidAppear` — answers "nothing" on a stream that is
    /// perfectly fine two seconds later. That single unanswered read is why no build ever switched.
    ///
    /// - Parameter candidate: Item the read was started for; checked by identity after every suspension.
    private func readTrack(of candidate: AVPlayerItem) async {
        var attempts = 0
        let deadline = ContinuousClock.now.advanced(by: Self.measureTimeout)
        for attempt in 1 ... Self.trackAttempts {
            guard !Task.isCancelled, item === candidate else { return }
            attempts = attempt
            if let measured = await ItemFrameRate.measure(candidate) {
                guard !Task.isCancelled, item === candidate else { return }
                measurement = (measured.rate, measured.format)
                resolution = nil
                update(reason: "measured at attempt \(attempt)")
                return
            }
            guard ContinuousClock.now < deadline else { break }
            do {
                try await Task.sleep(for: Self.trackRetryDelay)
            } catch {
                return
            }
        }
        guard !Task.isCancelled, item === candidate else { return }
        resolution = nil
        Self.logger.info("No usable video track after \(attempts) reads; the screen is left alone")
        update(reason: "no video track")
    }

    // MARK: - Verification

    /// Reads the manager back after the switch has had time to happen.
    private func scheduleVerification() {
        verification?.cancel()
        verification = Task { [weak self] in
            try? await Task.sleep(for: Self.verifyDelay)
            guard !Task.isCancelled else { return }
            self?.reportActualState()
        }
    }

    /// The evidence the owner reads on the television: what the display manager holds, whether the box allows
    /// matching, and whether the screen is in the middle of a switch.
    ///
    /// The rate is not read from the manager: `AVDisplayCriteria` has no readable properties in the public API,
    /// so the object can only be reported as present or absent, and the rate in the log is the one asked for.
    /// The mode-switch notifications are the proof that the television honoured it.
    private func reportActualState() {
        guard let manager = currentManager() else {
            Self.logger.info("Actual state: there is no window any more")
            return
        }
        let held = manager.preferredDisplayCriteria != nil
        let asked = requestedRate.map { "\($0) Hz" } ?? "nothing"
        let enabled = manager.isDisplayCriteriaMatchingEnabled
        let switching = manager.isDisplayModeSwitchInProgress
        var screen = "unknown"
        if let mode = window()?.windowScene?.screen.currentMode {
            screen = "\(Int(mode.size.width))x\(Int(mode.size.height))"
        }
        Self.logger.info(
            """
            Actual state: held=\(held, privacy: .public) \
            asked=\(asked, privacy: .public) \
            enabled=\(enabled, privacy: .public) \
            switching=\(switching, privacy: .public) \
            screen=\(screen, privacy: .public)
            """
        )
        reassertIfLost(reason: "post-write check")
    }

    /// Writes the request again when the screen dropped it — AVKit resets the criteria when it considers a
    /// full-screen presentation finished, and a mode the system has taken back must not look like ours.
    ///
    /// - Parameter reason: What noticed the loss, for the log line.
    private func reassertIfLost(reason: String) {
        guard let requestedRate, let manager = currentManager(), manager.preferredDisplayCriteria == nil,
              rewrites < Self.rewriteLimit else { return }
        rewrites += 1
        Self.logger.info("The screen dropped the request (\(reason, privacy: .public)); writing it again")
        publish(refreshRate: requestedRate, reason: "rewrite")
    }
}
