import AVFoundation
import AVKit
import os
import UIKit

/// The one writer of the window's display criteria.
///
/// tvOS never lets an app choose a display mode: `AVDisplayManager.preferredDisplayCriteria` is a request, and
/// whether it is honoured is the owner's business (`isDisplayCriteriaMatchingEnabled`). This type writes it,
/// reads it back, writes it again when the screen drops it, and takes it back — nothing else in the app touches
/// those criteria, which is what keeps one request one switch.
///
/// It also refuses to write at moments that switch a television twice or make the picture flicker: a request
/// that is already standing on the same screen is not written again, and a write is refused while a switch is
/// running, so the caller can ask again when it has settled. The owner's Apple TV restarted when a switch landed
/// in the middle of an item change (ADR 0059), so the refusal is deliberate and the caller defers on `false`.
@MainActor
final class DisplayWriter {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// Time between writing the request and reading the display manager back.
    private static let verifyDelay = Duration.milliseconds(800)

    /// How many times a request that vanished from the manager is written again, so a fight with AVKit cannot
    /// turn into a black screen on every layout pass.
    private static let rewriteLimit = 2

    /// Reads the window that draws the player. Evaluated on every use, never captured: a `nil` answer means
    /// "no window yet", and the player calls in again when one appears.
    private let window: @MainActor () -> UIWindow?

    /// Request this app has standing, with the format description it was made with — a rewrite needs both.
    private var request: (rate: Float, format: CMFormatDescription)?

    /// Window noted last, so a move to another window is told apart from a layout pass.
    private var seenWindow: ObjectIdentifier?

    /// Manager written to last. Weak: it belongs to a window, and leaving the player must still take the
    /// request back when the window is already on its way out.
    private weak var lastManager: AVDisplayManager?

    /// Work that reads the display manager back after a write.
    private var verification: Task<Void, Never>?

    /// How many times the request was written again after it vanished.
    private var rewrites = 0

    /// Creates the writer.
    ///
    /// - Parameter window: Reads the window that draws the player. Evaluated on every use, never captured.
    init(window: @escaping @MainActor () -> UIWindow?) {
        self.window = window
    }

    /// Whether the screen holds a request — this app's, or one it has to account for.
    var holdsRequest: Bool {
        request != nil || currentManager()?.preferredDisplayCriteria != nil
    }

    // MARK: - Window

    /// Notes the window on screen and says whether it is another one than last time.
    ///
    /// - Returns: `true` for a real move, `false` for a layout pass in the same window or no window yet.
    func noteWindow() -> Bool {
        guard let window = window() else { return false }
        let identifier = ObjectIdentifier(window)
        guard identifier != seenWindow else { return false }
        seenWindow = identifier
        return true
    }

    // MARK: - Writing

    /// Asks the screen for `rate`, unless the same request already stands or a switch is running.
    ///
    /// - Parameters:
    ///   - rate: Broadcast rate to ask for.
    ///   - format: Format description of the video track the rate belongs to.
    ///   - reason: What led here, for the log line — never user-facing.
    /// - Returns: `false` when nothing was written and the request is still owed to the screen.
    @discardableResult
    func ask(rate: Float, format: CMFormatDescription, reason: String) -> Bool {
        guard let window = window() else {
            Self.logger.info(
                "\(rate, privacy: .public) Hz deferred (\(reason, privacy: .public)): no window yet"
            )
            return false
        }
        seenWindow = ObjectIdentifier(window)
        let manager = window.avDisplayManager
        // The same request already standing on the same screen: writing it again would only make the system
        // re-evaluate a mode switch for nothing.
        if lastManager === manager, request?.rate == rate, manager.preferredDisplayCriteria != nil {
            Self.logger.debug("The screen already holds the request (\(reason, privacy: .public))")
            return true
        }
        // A switch this layer was not told about: writing now would queue a second one behind it.
        guard !manager.isDisplayModeSwitchInProgress else {
            Self.logger.info(
                "\(rate, privacy: .public) Hz deferred (\(reason, privacy: .public)): a switch is running"
            )
            return false
        }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        request = (rate, format)
        lastManager = manager
        // Reading straight back is the cheapest proof that the assignment was accepted at all: the manager
        // stores criteria by copy, and a criteria it refuses leaves nothing behind.
        Self.logger.info(
            """
            Asked for \(rate, privacy: .public) Hz (\(reason, privacy: .public)): \
            held=\(manager.preferredDisplayCriteria != nil, privacy: .public) \
            enabled=\(manager.isDisplayCriteriaMatchingEnabled, privacy: .public) \
            switching=\(manager.isDisplayModeSwitchInProgress, privacy: .public)
            """
        )
        verifyLater()
        return true
    }

    /// Takes the request back, so the screen returns to the mode its owner chose.
    ///
    /// - Parameter reason: What led here, for the log line.
    func withdraw(reason: String) {
        guard let manager = currentManager() else {
            request = nil
            Self.logger.info("Request withdrawn (\(reason, privacy: .public)): there is no window to ask")
            return
        }
        let wasHeld = manager.preferredDisplayCriteria != nil
        if wasHeld {
            manager.preferredDisplayCriteria = nil
        }
        request = nil
        lastManager = manager
        Self.logger.info(
            """
            Request withdrawn (\(reason, privacy: .public)): \
            wasHeld=\(wasHeld, privacy: .public) \
            heldNow=\(manager.preferredDisplayCriteria != nil, privacy: .public)
            """
        )
    }

    /// Writes the request again when the screen dropped it — AVKit resets the criteria when it considers a
    /// full-screen presentation finished, and a mode the system has taken back must not look like ours.
    ///
    /// - Parameter reason: What noticed the loss, for the log line.
    func reassertIfLost(reason: String) {
        guard let request, let manager = currentManager(), manager.preferredDisplayCriteria == nil,
              rewrites < Self.rewriteLimit else { return }
        rewrites += 1
        Self.logger.info("The screen dropped the request (\(reason, privacy: .public)); writing it again")
        ask(rate: request.rate, format: request.format, reason: "rewrite")
    }

    /// Forgets the read-back. The request itself stays on the screen until it is withdrawn.
    func stopVerifying() {
        verification?.cancel()
        verification = nil
    }

    // MARK: - Verification

    /// Reads the manager back after a switch has had time to happen.
    func verifyLater() {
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
        let asked = request.map { "\($0.rate) Hz" } ?? "nothing"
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

    /// Manager to write to: the current window's, or the one written to last when the window has gone.
    private func currentManager() -> AVDisplayManager? {
        window()?.avDisplayManager ?? lastManager
    }
}
