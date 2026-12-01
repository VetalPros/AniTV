import AVFoundation
import AVKit
import os
import UIKit

/// The one writer of the window's display criteria.
///
/// tvOS never lets an app choose a display mode: `AVDisplayManager.preferredDisplayCriteria` is a request, and
/// whether it is honoured is the owner's business (`isDisplayCriteriaMatchingEnabled`). This type writes it,
/// writes it again only when the owner of the session asks for the single allowed restore, and takes it back —
/// nothing else in the app touches those criteria, which is what keeps one request one switch.
///
/// It also refuses to write at moments that switch a television twice or make the picture flicker: a request
/// that is already standing on the same screen is not written again, and a write is refused while a switch is
/// running, so the caller can ask again when it has settled.
@MainActor
final class DisplayWriter {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    /// Reads the window that draws the player. Evaluated on every use, never captured: a `nil` answer means
    /// "no window yet", and the player calls in again when one appears.
    private let window: @MainActor () -> UIWindow?

    /// Request this app has standing, with the format description it was made with — a restore needs both.
    private var request: (rate: Float, format: CMFormatDescription)?

    /// Window noted last, so a move to another window is told apart from a layout pass.
    private var seenWindow: ObjectIdentifier?

    /// Manager written to last. Weak: it belongs to a window, and leaving the player must still take the
    /// request back when the window is already on its way out.
    private weak var lastManager: AVDisplayManager?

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

    /// Whether the window itself still holds a request. This is what the session asks after an item replacement;
    /// `holdsRequest` above is about what this app has asked, which stays true for the whole session.
    var screenHoldsRequest: Bool {
        currentManager()?.preferredDisplayCriteria != nil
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
        Self.logger.info(
            """
            Asked for \(rate, privacy: .public) Hz (\(reason, privacy: .public)): \
            held=\(manager.preferredDisplayCriteria != nil, privacy: .public) \
            enabled=\(manager.isDisplayCriteriaMatchingEnabled, privacy: .public) \
            switching=\(manager.isDisplayModeSwitchInProgress, privacy: .public)
            """
        )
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

    /// Writes the standing request again after the screen lost it. The caller allows this once per session.
    ///
    /// - Returns: `true` when a request was written.
    @discardableResult
    func restore() -> Bool {
        guard let request, let manager = currentManager(), manager.preferredDisplayCriteria == nil else {
            return false
        }
        manager.preferredDisplayCriteria = AVDisplayCriteria(
            refreshRate: request.rate,
            formatDescription: request.format
        )
        lastManager = manager
        Self.logger.info("Request restored after item replacement (\(request.rate, privacy: .public) Hz)")
        return true
    }

    /// Manager to write to: the current window's, or the one written to last when the window has gone.
    private func currentManager() -> AVDisplayManager? {
        window()?.avDisplayManager ?? lastManager
    }
}
