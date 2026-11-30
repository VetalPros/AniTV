import AniLibertyKit
import AVFoundation
import AVKit
import Foundation
import os
import UIKit

/// `AVPlayerViewController` that keeps its custom transport-bar entry in place and owns the window's display
/// criteria.
///
/// AVKit builds the transport bar lazily and drops items assigned before it exists, so the entry is
/// re-applied for the first seconds after the view appears. The display criteria are published by this
/// controller — through ``DisplayMode`` — because AVKit's own automatic matching has nothing to read from an
/// AniLiberty playlist; see ``DisplayMode`` for the whole story.
final class QualityPlayerViewController: AVPlayerViewController {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "TransportBar")

    private static let settleTicks = 6

    var menuProvider: (() -> (items: [UIMenuElement], signature: String))?

    // Called when focus enters or leaves the custom overlay.

    /// The skip hint, used to tell "our controls have focus" from "the player's own controls have it".
    weak var overlayView: SkipHintOverlayView?

    /// Whether the hint is currently shown.
    var overlayIsVisible = false

    /// Whether the model wants the hint on screen right now. What is actually drawn is decided by
    /// ``syncOverlayVisibility()``, which also has to keep the hint off a black picture.
    var hintIsWanted = false

    // MARK: Display mode

    /// Whether the viewer lets the display follow the video's frame rate («Настройки»).
    ///
    /// Off means "change nothing": whatever this controller asked for before is taken back and no new request
    /// is made, so the screen stays in the mode its owner chose.
    var matchesDisplayFrameRate = true {
        didSet {
            guard oldValue != matchesDisplayFrameRate else { return }
            refreshDisplayMode()
        }
    }

    /// Whether the television is in the middle of a display mode switch, when the picture is black.
    private(set) var isDisplayModeSwitching = false

    /// Asks the window for the frame rate of the item in the player.
    private lazy var displayMode = DisplayMode { [weak self] in
        self?.view.window?.avDisplayManager
    }

    /// Watches the item in the player, which a quality or episode switch replaces.
    private var currentItemObservation: NSKeyValueObservation?

    /// Observers of the display manager's mode-switch notifications.
    private var modeSwitchObservers: [NSObjectProtocol] = []

    /// The item in the player is what the display follows, so every replacement re-applies the criteria.
    override var player: AVPlayer? {
        didSet {
            currentItemObservation = player?.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    self?.refreshDisplayMode()
                }
            }
        }
    }

    /// Preferred focus: the hint, while it is on screen.
    ///
    /// There is one control now, so keeping the hint focused is what makes Select press it — the owner's
    /// report that Right only scrubbed was exactly this: the hint never held focus. Nothing else lives in the
    /// overlay, so there is no second control to reach and no reason to hand focus back.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if overlayIsVisible, let overlayView {
            return [overlayView]
        }
        return super.preferredFocusEnvironments
    }

    /// Routes a focus request to the hint.
    ///
    /// This happens once per appearance of the hint. The controller does **not** keep the overlay as its
    /// preferred focus environment: doing that traps focus inside the hint, the transport bar never opens and
    /// the focus engine has nothing to report.
    func requestOverlayFocus() {
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    private var appliedSignature: String?

    private var remainingTicks = 0
    private var refreshTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        observeDisplayModeSwitching()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyMenuItems()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        remainingTicks = Self.settleTicks
        applyMenuItems()
        // The window — and with it the display manager — exists from here on. The item may have been put in
        // the player long before, so this is the first moment the request can actually be made.
        refreshDisplayMode()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyMenuItems()
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
        // Leaving the player must leave the screen in its ordinary mode, whatever this controller asked for.
        displayMode.clear()
    }

    func applyMenuItems() {
        guard let payload = menuProvider?() else { return }
        // While the bar is being built the entry is re-applied unconditionally; afterwards only when
        // what it shows changed, so the menu does not close under the viewer's finger.
        guard remainingTicks > 0 || payload.signature != appliedSignature else { return }
        transportBarCustomMenuItems = payload.items
        appliedSignature = payload.signature
        if remainingTicks > 0 {
            remainingTicks -= 1
        }
        if remainingTicks == 0 {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
        Self.logger.info("Transport bar quality menu applied (\(payload.signature, privacy: .public))")
    }

    // MARK: Display mode

    /// Publishes the criteria of whatever is in the player, or takes them back when the viewer said so.
    ///
    /// Called when the window appears, when the item changes (a new episode or another quality) and when the
    /// setting changes. Called with no item or with matching switched off, it removes the request instead of
    /// making one.
    func refreshDisplayMode() {
        guard matchesDisplayFrameRate, let item = player?.currentItem else {
            displayMode.clear()
            return
        }
        displayMode.apply(item: item)
    }

    /// Hands the window back to its ordinary mode: no request at all.
    func clearDisplayMode() {
        displayMode.clear()
    }

    /// Shows the hint when the model wants it, and hides it otherwise.
    ///
    /// A display mode switch blacks the picture out for a moment, and a hint hanging on a black frame is
    /// exactly what the viewer should not see: the hint goes away for the switch and comes back — with its
    /// focus — once the picture does.
    func syncOverlayVisibility() {
        guard let overlay = overlayView else { return }
        let visible = hintIsWanted && !isDisplayModeSwitching
        overlay.isHidden = !visible
        guard visible != overlayIsVisible else { return }
        overlayIsVisible = visible
        // Ask for focus once, then leave the focus engine alone: keeping the overlay as the preferred
        // environment would trap focus inside it and the transport bar could never open.
        if visible {
            requestOverlayFocus()
        }
    }

    /// Listens for the television actually changing mode.
    ///
    /// These notifications come from `AVDisplayManager` and describe the screen, not this app: they fire for a
    /// switch the system performs on our request, and the picture is black from start to end.
    private func observeDisplayModeSwitching() {
        guard modeSwitchObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let switches: [(NSNotification.Name, Bool)] = [
            (.AVDisplayManagerModeSwitchStart, true),
            (.AVDisplayManagerModeSwitchEnd, false),
        ]
        modeSwitchObservers = switches.map { name, began in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.displayModeSwitch(began: began)
                }
            }
        }
    }

    /// Hides the hint while the picture is black for a mode switch, and brings it back afterwards.
    private func displayModeSwitch(began: Bool) {
        guard began != isDisplayModeSwitching else { return }
        isDisplayModeSwitching = began
        syncOverlayVisibility()
        if began {
            // The hint may have been the focused item: hiding it has to hand focus on rather than leave it
            // sitting on an invisible view.
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }
}
