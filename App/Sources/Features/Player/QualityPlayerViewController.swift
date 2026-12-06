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

    /// The display-mode log, kept in the same category as ``DisplayMode`` so the owner can watch the whole
    /// story of a request on the television with one filter.
    private static let displayLogger = Logger(subsystem: "tv.anitv.client", category: "DisplayMode")

    private static let settleTicks = 6

    var menuProvider: (() -> (items: [UIMenuElement], signature: String))?

    /// The info panel's own tabs, asked for whenever the bar is (re)built.
    ///
    /// AVKit builds the info menu lazily, exactly like the transport entries, and a list handed over before it
    /// exists is dropped: this provider is therefore re-asked on the same ticks as the menu.
    var infoTabsProvider: (() -> [UIViewController])?

    /// The skip hint, used to tell "our controls have focus" from "the player's own controls have it".
    weak var overlayView: SkipHintOverlayView?

    /// Whether the hint is currently shown.
    var overlayIsVisible = false

    /// Whether the model wants the hint on screen right now. What is actually drawn is decided by
    /// ``syncOverlayVisibility()``, which also has to keep the hint off a black picture.
    var hintIsWanted = false

    /// Position of the episode on screen, so a switch can close the transport bar again.
    var episodeOrdinal = 0

    /// Whether the viewer opened the transport bar in this episode.
    ///
    /// While it is closed the pill is what the remote should reach, so the controller prefers it. Once the bar
    /// has been opened the system UI is what focus has to move through, and the controller stops pointing the
    /// engine at the overlay: an environment that always answers "the pill" made the bar's own controls
    /// unreachable (measured 2026-12-06: Right walked back to the pill instead of the bar). A new episode
    /// resets it, so its opening offers the pill again.
    var transportBarWasRevealed = false

    // MARK: Display mode

    /// Whether the viewer lets the display follow the video's frame rate («Настройки»).
    ///
    /// Off means "change nothing": whatever this controller asked for before is taken back and no new request
    /// is made, so the screen stays in the mode its owner chose.
    var matchesDisplayFrameRate = true {
        didSet {
            guard oldValue != matchesDisplayFrameRate else { return }
            displayMode.setMatchesFrameRate(matchesDisplayFrameRate)
        }
    }

    /// Whether the television is in the middle of a display mode switch, when the picture is black.
    private(set) var isDisplayModeSwitching = false

    /// Asks the window for the frame rate of the item in the player.
    private lazy var displayMode = DisplayMode { [weak self] in
        self?.view.window
    }

    /// Watches the item in the player, which a quality or episode switch replaces.
    private var currentItemObservation: NSKeyValueObservation?

    /// Watches playback actually starting: the request only means something once the picture runs.
    private var playbackObservation: NSKeyValueObservation?

    /// Carries the window changing under the player — AVKit's full-screen presentation, and the way back.
    private var windowProbe: PlayerWindowProbe?

    /// Decides once the player has left the screen whether the request has to go with it.
    private var departureCheck: Task<Void, Never>?

    /// Observers of the display manager's mode-switch notifications.
    private var modeSwitchObservers: [NSObjectProtocol] = []

    /// Observers of the app leaving and returning to the screen.
    private var appLifecycleObservers: [NSObjectProtocol] = []

    /// The item in the player is what the display follows, so every replacement re-applies the criteria.
    override var player: AVPlayer? {
        didSet {
            // The rate read must stop before AVPlayer detaches the old item, and KVO on `currentItem`
            // arrives after that: this hook is the only synchronous point in between (ADR 0059).
            (oldValue as? DisplaySafePlayer)?.willReplaceCurrentItem = nil
            (player as? DisplaySafePlayer)?.willReplaceCurrentItem = { [weak self] in
                self?.displayMode.itemWillBeReplaced()
            }
            currentItemObservation = player?.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    self?.refreshDisplayMode()
                }
            }
            playbackObservation = player?.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                guard player.timeControlStatus == .playing else { return }
                Task { @MainActor in
                    self?.displayMode.reassert(reason: "playback started")
                }
            }
        }
    }

    /// Preferred focus: the pill while it is on screen and the viewer has not opened the transport bar yet.
    ///
    /// The owner's report that Right only scrubbed was a pill that never held focus, so the pill is the
    /// controller's answer while the bar is closed. Once the bar has been opened it belongs to the system UI,
    /// and an answer that keeps pointing at the pill makes the bar's own controls unreachable; from that moment
    /// the controller hands focus back to AVKit. A new episode clears the flag, so its opening offers the pill
    /// again.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if overlayIsVisible, !transportBarWasRevealed, let overlayView {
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

    /// Titles of the info tabs currently handed to AVKit.
    private var appliedInfoTabTitles: [String] = []

    private var remainingTicks = 0
    private var refreshTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        displayMode.setMatchesFrameRate(matchesDisplayFrameRate)
        // The episode opens on the picture alone. This is the last moment before the controller is on screen,
        // which is the state Apple's documentation asks for; `pressesBegan` turns it back on at the first press.
        showsPlaybackControls = false
        // Read once, at the start: AVKit's automatic matching is switched off by the wrapper before the
        // player is shown, and if anything ever turns it back on the log says so before the criteria fight.
        Self.displayLogger.info(
            "Player loaded: automatic display matching=\(self.appliesPreferredDisplayCriteriaAutomatically, privacy: .public)"
        )
        observeDisplayModeSwitching()
        observeAppLifecycle()
        installWindowProbe()
        applyInfoTabs()
    }

    /// Takes the request back while the app is not on the screen, and makes it again on the way back.
    ///
    /// Pressing Menu twice leaves AniTV without dismissing the player, so `viewDidDisappear` never sees the
    /// television revert: the app is suspended with its 24 Hz request still standing, and the home screen
    /// would be drawn in the film's mode.
    private func observeAppLifecycle() {
        guard appLifecycleObservers.isEmpty else { return }
        let center = NotificationCenter.default
        appLifecycleObservers = [
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayMode.clear(reason: "app left the screen") }
            },
            center.addObserver(
                forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshDisplayMode() }
            },
        ]
    }

    /// Keeps a view inside the player's content so every move to another window reaches ``DisplayMode``.
    private func installWindowProbe() {
        guard windowProbe == nil, let overlay = contentOverlayView else { return }
        let probe = PlayerWindowProbe()
        probe.translatesAutoresizingMaskIntoConstraints = false
        probe.isUserInteractionEnabled = false
        probe.isAccessibilityElement = false
        probe.onWindowChange = { [weak self] _ in
            self?.displayMode.windowDidChange()
        }
        overlay.addSubview(probe)
        NSLayoutConstraint.activate([
            probe.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            probe.topAnchor.constraint(equalTo: overlay.topAnchor),
            probe.widthAnchor.constraint(equalToConstant: 1),
            probe.heightAnchor.constraint(equalToConstant: 1),
        ])
        windowProbe = probe
    }

    /// Keeps AVKit out of the display criteria: they have exactly one owner, this controller.
    ///
    /// The property is documented as not to be changed during full-screen presentation, so it is not rewritten
    /// on every appearance — only when something turned it back on, which is worth a line in the log because
    /// AVKit's own request would then compete with ours.
    private func reassertAutomaticMatchingOff() {
        guard appliesPreferredDisplayCriteriaAutomatically else { return }
        appliesPreferredDisplayCriteriaAutomatically = false
        Self.displayLogger.info("AVKit's automatic display matching was on again; switched it off")
    }

    /// A layout pass is the fallback for a window change the probe did not see: it is cheap and re-publishes
    /// the request only when the window really is another one.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        displayMode.windowDidChange()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyMenuItems()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        departureCheck?.cancel()
        departureCheck = nil
        remainingTicks = Self.settleTicks
        applyMenuItems()
        // The window — and with it the display manager — exists from here on. The item may have been put in
        // the player long before, so this is the first moment the request can actually be made.
        reassertAutomaticMatchingOff()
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
        // Being *covered* is not leaving: a presentation over the player (AVKit makes one for full-screen
        // playback) would otherwise take the request back a moment after it was made.
        if isBeingDismissed || isMovingFromParent || navigationController?.isBeingDismissed == true {
            displayMode.clear(reason: "player dismissed")
            return
        }
        departureCheck?.cancel()
        departureCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            // Still on screen: covered, so the request stays. Really gone: no window, nothing presented by us.
            guard viewIfLoaded?.window == nil, presentedViewController == nil else { return }
            displayMode.clear(reason: "player left the screen")
        }
    }

    /// Removed from its host is the definitive "this player is gone", and SwiftUI's dismissal is exactly that.
    override func willMove(toParent parent: UIViewController?) {
        super.willMove(toParent: parent)
        guard parent == nil else { return }
        departureCheck?.cancel()
        departureCheck = nil
        displayMode.clear(reason: "player removed from its host")
    }

    func applyMenuItems() {
        applyInfoTabs()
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

    /// Hands the info panel its own tabs.
    ///
    /// AVKit builds the info menu lazily, exactly like the transport entries, and a list handed over before it
    /// exists is dropped: the provider is asked again on the same ticks as the menu, and re-applied only when the
    /// set of tabs really changed.
    func applyInfoTabs() {
        guard let tabs = infoTabsProvider?() else { return }
        let titles = tabs.map { $0.title ?? "" }
        guard titles != appliedInfoTabTitles else { return }
        appliedInfoTabTitles = titles
        customInfoViewControllers = tabs
        Self.logger
            .info(
                "Info panel tabs applied (\(titles.count, privacy: .public)): \(titles.joined(separator: ","), privacy: .public)"
            )
    }

    // MARK: Display mode

    /// Publishes the criteria of whatever is in the player, or takes them back when the viewer said so.
    ///
    /// Called when the window appears, when the item changes (a new episode or another quality) and when the
    /// setting changes. The decision itself lives in ``DisplayMode``: with matching switched off it withdraws
    /// whatever is on the screen instead of making a request, and per item it reads nothing at all.
    func refreshDisplayMode() {
        displayMode.setMatchesFrameRate(matchesDisplayFrameRate)
        guard let player, let item = player.currentItem else {
            displayMode.clear(reason: "no item in the player")
            return
        }
        displayMode.apply(item: item, in: player)
    }

    /// Hands the window back to its ordinary mode: no request at all.
    func clearDisplayMode() {
        displayMode.clear(reason: "player taken off the screen")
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
        Self.logger
            .info(
                "Skip pills visible=\(visible, privacy: .public) wanted=\(self.hintIsWanted, privacy: .public) modeSwitch=\(self.isDisplayModeSwitching, privacy: .public)"
            )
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
        displayMode.noteDisplayModeSwitch(began: began)
        guard began != isDisplayModeSwitching else { return }
        Self.logger.info("Display mode switch began=\(began, privacy: .public)")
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
