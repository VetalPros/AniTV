import AVKit
import os
import UIKit

/// The transport bar's first appearance, and the pill's removal.
///
/// Split from `QualityPlayerViewController` only to keep both files inside the lint budget; this is the same
/// controller, and everything here is a member of it.
extension QualityPlayerViewController {
    /// Says in the log what the remote did to the player, so a press that never reaches the controller can be
    /// told from one that does.
    static let transportLogger = Logger(subsystem: "tv.anitv.client", category: "PlayerTransportBar")

    /// The first press of the remote brings the transport bar back, as tvOS usually does.
    ///
    /// `showsPlaybackControls` is switched off before the player is on screen, which is the moment Apple's
    /// documentation allows; the one-way reveal below is the only change made while the player is on screen,
    /// and the tests check the bar still works afterwards. The press is then handed to AVKit's own handling
    /// (`super`), which is what keeps play/pause, Select and the menu exactly as first-party as they were:
    /// nothing here forwards a press to a player by hand.
    ///
    /// Play/pause is deliberately not one of the revealing presses: it belongs to the picture, so pressing it
    /// first pauses the episode without opening the interface. Menu is not one of them either, so leaving the
    /// player stays a single press.
    ///
    /// AVKit answers play/pause from the transport bar itself, and a bar that is switched off has nothing to
    /// answer with (measured 2026-12-06: the press arrived here as type 6 with `barHidden=true`, and the
    /// picture kept running). The toggle below is the player's own command, not a press handed back to AVKit —
    /// forwarding the press is what recursed into `EXC_BAD_ACCESS` in 406f46f. It only runs while the bar is
    /// hidden, so a revealed bar keeps its first-party handling.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let hidden = !showsPlaybackControls
        for press in presses {
            Self.transportLogger
                .info(
                    "Player pressesBegan type=\(press.type.rawValue, privacy: .public) barHidden=\(hidden, privacy: .public)"
                )
        }
        if hidden, presses.contains(where: { $0.type == .playPause }) {
            togglePlayback()
            return
        }
        let opensTheBar = presses.contains { Self.revealingPresses.contains($0.type) }
        // Select on the pill is the skip itself. Revealing the bar would move focus into AVKit mid-press and
        // cancel the button's own action (measured 2026-12-06: focus left the pill for `_AVFocusContainerView`
        // 40 ms after the press, and nothing skipped), so while an offer is on screen Select is the pill's.
        let selectOnThePill = overlayIsVisible && presses.contains { $0.type == .select }
        if hidden, opensTheBar, !selectOnThePill {
            revealPlaybackControls()
        }
        super.pressesBegan(presses, with: event)
    }

    /// Pauses or resumes the picture, for a play/pause press made while the bar is closed.
    private func togglePlayback() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
            Self.transportLogger.info("Play/pause with the bar closed: paused")
        } else {
            player.play()
            Self.transportLogger.info("Play/pause with the bar closed: playing")
        }
    }

    /// Presses that bring the transport bar back. Play/pause is not one of them, and neither is Menu.
    private static let revealingPresses: Set<UIPress.PressType> = [
        .select, .upArrow, .downArrow, .leftArrow, .rightArrow,
    ]

    /// Turns the transport bar on for good, once per episode.
    private func revealPlaybackControls() {
        showsPlaybackControls = true
        transportBarWasRevealed = true
        Self.transportLogger.info("Transport bar revealed by the first press of the remote")
        // The pill is no longer the controller's answer, but it may be holding focus right now: the engine has
        // to choose again, or the bar would appear with the pill still focused.
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// Starts another episode the way the first one started: the picture, and no transport bar over it.
    func hidePlaybackControlsForNewEpisode() {
        guard showsPlaybackControls else { return }
        showsPlaybackControls = false
        transportBarWasRevealed = false
        Self.transportLogger.info("Transport bar hidden for the new episode")
    }

    /// Takes the pill off the screen and forgets its state.
    ///
    /// The overlay belongs to one offer: the coordinator builds a fresh view for the next one, and this makes
    /// sure the focus engine is not left pointing at a view that is no longer in the hierarchy.
    func clearOverlay() {
        overlayView?.removeFromSuperview()
        overlayView = nil
        hintIsWanted = false
        overlayIsVisible = false
    }
}
