import AVKit
import os
import UIKit

/// Hosts the system player and, above it, the app's own skip pills.
///
/// **Why the pills are no longer in `AVPlayerViewController.contentOverlayView`.** Measured on the simulator
/// (`PlayerFocus` log, 2026-12-06): the pill takes focus, and 80 ms later AVKit's own full-screen focus item
/// `_AVFocusContainerView` (1920×1080) takes it back; the pill only wins on a second `setNeedsFocusUpdate`. A
/// control whose focus is contested by the player's own focus container is a control whose directional press
/// depends on which of the two the engine believes it is moving inside — and on the owner's television, with the
/// transport bar closed, Right goes to the player and scrubs instead of moving to the second pill. Here the pills
/// live in a view of the app's own, a sibling of the whole player: the engine resolves pill → pill inside that
/// row and the player's view is not even an ancestor of it, so its press handling is out of the chain.
///
/// **Why the transport bar starts hidden.** The owner wants the opening seconds of an episode — and of the next
/// one — to be just the picture. `showsPlaybackControls` is the only switch the system offers; it is set before
/// the player is on screen, and the first press of the remote turns it back on, which is what the viewer asked
/// for. Apple's note that the property should not be changed while the controller is on screen is why the
/// switch is one-way, once, and why the tests check that the bar still works after it.
final class PlayerHostViewController: UIViewController {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "PlayerTransportBar")

    /// The system player, with the app's menus, info tabs and display-mode ownership.
    let player = QualityPlayerViewController()

    /// What the model wants on screen, `nil` when the offer is over.
    private var offer: SkipOffer?

    /// The offer the pills were last configured with, so a countdown tick does not rebuild them.
    private var appliedOffer: SkipOffer?

    /// The pills of the current offer. Every offer gets a freshly built view, so its first frame is final.
    private var pills: SkipHintOverlayView?

    /// Whether the pills are on screen right now.
    private(set) var pillsAreVisible = false

    /// Whether the transport bar is still waiting for the first press of the remote.
    private(set) var playbackControlsAreHidden = true

    /// Ordinal of the episode on screen, so the app can tell an episode switch from a quality switch.
    var episodeOrdinal = 0

    /// Trailing inset of the hint.
    private static let overlayInset: CGFloat = 120

    /// How far the hint sits above the bottom edge.
    ///
    /// The transport bar is drawn over the bottom ~200 pt of the screen (scrubber, elapsed time, the quality and
    /// audio chips), so the hint lives above that band instead of hiding whenever the bar is open.
    private static let overlayBottomInset: CGFloat = 300

    /// One offer of the skip pills, as the model describes it.
    struct SkipOffer: Equatable {
        let title: String
        let watchTitle: String
        let offersWatch: Bool
        let watchLeads: Bool
        let remaining: TimeInterval?
        let total: TimeInterval?
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(player)
        player.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(player.view)
        NSLayoutConstraint.activate([
            player.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            player.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            player.view.topAnchor.constraint(equalTo: view.topAnchor),
            player.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        player.didMove(toParent: self)
        // Before the player is on screen: the only moment the property is meant to be set.
        player.showsPlaybackControls = false
        player.onOverlayConditionsChanged = { [weak self] in
            self?.syncPills()
        }
    }

    /// Focus: the pills while they are on screen, the player itself otherwise.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if pillsAreVisible, let pills {
            return [pills]
        }
        return [player]
    }

    // MARK: Pills

    /// Hands the row the current offer; `nil` takes it away.
    func apply(offer: SkipOffer?, onSkip: @escaping () -> Void, onWatch: @escaping () -> Void) {
        self.offer = offer
        self.onSkip = onSkip
        self.onWatch = onWatch
        syncPills()
    }

    private var onSkip: (() -> Void)?
    private var onWatch: (() -> Void)?

    /// Shows, updates or removes the pills, as the model and the display-mode switch allow.
    ///
    /// A display mode switch blacks the picture out for a moment, and a hint hanging on a black frame is exactly
    /// what the viewer should not see: the pills go away for the switch and come back — with their focus — once
    /// the picture does.
    private func syncPills() {
        guard let offer, !player.isDisplayModeSwitching else {
            removePills()
            return
        }
        if let pills {
            guard offer != appliedOffer else { return }
            if Self.describesSameRow(offer, appliedOffer) {
                // Only the ring moved: changing the image keeps the pill's size and its pressed state.
                if let remaining = offer.remaining, let total = offer.total {
                    pills.updateCountdown(remaining: remaining, total: total)
                }
            } else {
                pills.configure(
                    title: offer.title,
                    watchTitle: offer.watchTitle,
                    offersWatch: offer.offersWatch,
                    watchLeads: offer.watchLeads,
                    countdown: offer.remaining.flatMap { remaining in offer.total.map { (remaining, $0) } }
                )
            }
            appliedOffer = offer
            return
        }
        showPills(offer)
    }

    /// Whether two offers ask for the same row, with only the countdown moved.
    private static func describesSameRow(_ offer: SkipOffer, _ applied: SkipOffer?) -> Bool {
        guard let applied else { return false }
        return offer.title == applied.title
            && offer.watchTitle == applied.watchTitle
            && offer.offersWatch == applied.offersWatch
            && offer.watchLeads == applied.watchLeads
            && offer.total == applied.total
    }

    /// Builds the row complete and puts it on screen in one layout pass.
    ///
    /// The view is configured **before** it is added — order, both titles and the ring — and the layout is forced
    /// before the next frame is drawn, so the first frame of an offer is the capsule the viewer should see. A
    /// pill that appears with its default 60×24 pt body is a small rounded rectangle for a second.
    private func showPills(_ offer: SkipOffer) {
        let pills = SkipHintOverlayView()
        pills.configure(
            title: offer.title,
            watchTitle: offer.watchTitle,
            offersWatch: offer.offersWatch,
            watchLeads: offer.watchLeads,
            countdown: offer.remaining.flatMap { remaining in offer.total.map { (remaining, $0) } }
        )
        pills.onSkip = { [weak self] in self?.onSkip?() }
        pills.onWatch = { [weak self] in self?.onWatch?() }
        pills.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pills)
        NSLayoutConstraint.activate([
            pills.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.overlayInset),
            pills.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.overlayBottomInset),
            pills.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: Self.overlayInset),
        ])
        // One pass: constraints resolved, the glass background laid out at its final size, nothing animated.
        UIView.performWithoutAnimation {
            view.layoutIfNeeded()
        }
        self.pills = pills
        appliedOffer = offer
        pillsAreVisible = true
        Self.logger
            .info(
                "Skip pills shown: leading=\(pills.leadingButton?.name ?? "none", privacy: .public) watch=\(offer.offersWatch, privacy: .public)"
            )
        requestPillsFocus()
    }

    private func removePills() {
        guard let pills else { return }
        pills.removeFromSuperview()
        self.pills = nil
        appliedOffer = nil
        guard pillsAreVisible else { return }
        pillsAreVisible = false
        Self.logger.info("Skip pills hidden")
        // The focused item is gone: the engine has to be told to choose another one rather than keep an
        // invisible view focused.
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// Focus moves to the leading pill once, when the offer appears.
    private func requestPillsFocus() {
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: Transport bar

    /// The first press of the remote brings the transport bar back, as tvOS usually does.
    ///
    /// While an offer is on the screen only Up and Down bring the bar: they cannot move inside a horizontal row
    /// of two pills, so they are the player's anyway. Select and Left/Right belong to the pills — and revealing
    /// the bar on those measurably pulled focus back from the second pill to the first one 100 ms into a Right
    /// press (2026-12-06, `PlayerFocus` log), because the bar is a focus environment of its own and the engine
    /// re-resolves focus when it appears.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let leavesTheRow = presses.contains { $0.type == .upArrow || $0.type == .downArrow }
        if playbackControlsAreHidden, !presses.isEmpty, pills == nil || leavesTheRow {
            revealPlaybackControls(reason: "remote pressed")
        }
        // Play/pause is the player's, and the player is a child, so the responder chain of a focused pill does
        // not pass through AVKit any more. Handing the press to the player is not an option — AVKit answers by
        // forwarding it up its own chain, which lands back here and recursed until the app crashed (2026-12-06,
        // exp `AniTV-2026-12-06-144342`), so the one thing the button does is done here, directly.
        if presses.contains(where: { $0.type == .playPause }) {
            togglePlayback()
            return
        }
        super.pressesBegan(presses, with: event)
    }

    /// The play/pause button, which the player itself no longer receives while the pills hold focus.
    private func togglePlayback() {
        guard let avPlayer = player.player else { return }
        if avPlayer.timeControlStatus == .playing {
            avPlayer.pause()
            Self.logger.info("Play/pause pressed: paused")
        } else {
            avPlayer.play()
            Self.logger.info("Play/pause pressed: playing")
        }
    }

    /// Starts another episode the way the first one started: the picture, and no transport bar over it.
    func hidePlaybackControlsForNewEpisode() {
        guard !playbackControlsAreHidden else { return }
        playbackControlsAreHidden = true
        player.showsPlaybackControls = false
        Self.logger.info("Transport bar hidden for the new episode")
    }

    /// Turns the transport bar on for good.
    ///
    /// - Parameter reason: What asked for it, for the log.
    func revealPlaybackControls(reason: String) {
        guard playbackControlsAreHidden else { return }
        playbackControlsAreHidden = false
        player.showsPlaybackControls = true
        Self.logger.info("Transport bar revealed (\(reason, privacy: .public))")
        // The bar is a focus environment of its own; the engine has to be asked to look again, or a viewer who
        // pressed Down on the player would see the bar and still be unable to reach it.
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }
}
