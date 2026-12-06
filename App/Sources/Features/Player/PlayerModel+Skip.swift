import AniLibertyKit
import AVFoundation
import Foundation
import os

/// The skip pills' table, countdown and actions, split from `PlayerModel` the way the episode and
/// progress rules are: the session file keeps the lifecycle, this one keeps what the pills do.
extension PlayerModel {
    // MARK: Skip intro / outro

    /// Acts on the primary pill: seeks past the segment, or hands over to the next episode.
    func performHintAction() {
        guard let hint else { return }
        handledSegmentKey = hintSegment.map(Self.key(for:))
        switch hint.action {
        case let .skip(skip):
            seekPast(skip)
            activeSkip = nil
            Self.logger.info("Skipped \(String(describing: skip.kind), privacy: .public) segment")
        case .nextEpisode:
            Self.logger.info("Next episode requested from the hint")
            // The same switch the transport bar performs: the player is not dismissed, so the detail screen
            // never flashes back between two episodes.
            playNext()
        }
        hideHint()
    }

    /// «Смотреть»: keeps the picture where it is and takes both pills away.
    ///
    /// The segment is remembered as handled, so the offer does not come back for it; the viewer chose to watch
    /// it, not to be asked again.
    func dismissHint() {
        guard hint != nil else { return }
        handledSegmentKey = hintSegment.map(Self.key(for:))
        hideHint()
        Self.logger.info("Hint dismissed without skipping")
    }

    /// Seeks to the end of `segment` and keeps playing.
    private func seekPast(_ segment: SkipTimecode) {
        player.seek(
            to: CMTime(seconds: segment.end, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        player.play()
    }

    // The hint is never hidden by focus or by presses — only by its countdown, by its own controls, and by
    // leaving the segment.
    //
    // An earlier build hid it while the viewer was in the system controls, using focus as the signal. It
    // looked reasonable and behaved terribly: the moment the viewer pressed Right to reach «Смотреть», focus
    // left the overlay for a frame, the hint disappeared and the button they were aiming at vanished. A
    // control that hides while you reach for it is worse than one that overlaps. The layout keeps the pills
    // clear of the transport bar instead.

    func addPlayheadObserver() {
        guard timeObserver == nil else { return }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: Self.playheadInterval,
            queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            Task { @MainActor in
                self?.notePlayhead(seconds)
                self?.updateSkip(for: seconds)
                self?.saveProgressIfDue(at: seconds)
            }
        }
    }

    /// Says in the log when the playhead is somewhere the ordinary polling cannot have put it.
    ///
    /// One poll covers half a second, so a bigger step is a seek — the remote's ±10 s, a pressed pill, or the
    /// resume seek. Logged because "the press scrubbed instead of moving focus" is a seek, and only the log can
    /// tell it from the playhead simply running on.
    private func notePlayhead(_ seconds: Double) {
        defer { lastObservedPlayhead = seconds }
        guard let previous = lastObservedPlayhead, abs(seconds - previous) > 2.5 else { return }
        Self.logger
            .info(
                "Playhead jumped from \(previous, privacy: .public)s to \(seconds, privacy: .public)s"
            )
    }

    /// Applies the behaviour table to whatever segment the playhead is inside.
    ///
    /// The table lives here, once:
    ///
    /// | segment | setting | left, focused     | right             | countdown | at zero        |
    /// | ------- | ------- | ----------------- | ----------------- | --------- | -------------- |
    /// | opening | on      | «Смотреть»        | «Пропустить»+ring | 5 s       | skip           |
    /// | opening | off     | «Пропустить»+ring | «Смотреть»        | 10 s      | both go        |
    /// | ending  | on      | «Смотреть»        | «Пропустить»+ring | 5 s       | skip, then on  |
    /// | ending  | off     | «Пропустить»+ring | «Смотреть»        | 10 s      | both go        |
    ///
    /// "Skip, then on": after the ending is skipped, autoplay starts the next episode, or — with autoplay off —
    /// the single «Следующая серия» pill is offered.
    /// A pill belongs to the segment that raised it: leaving the segment — by a seek or by playing out of it —
    /// takes the pill and its countdown away, and coming back offers the segment again from the start. A
    /// segment that was already handled (pressed, watched, or counted out) is never offered again.
    func updateSkip(for playhead: Double) {
        let skip = TimecodeResolver.activeSkip(for: timecodes, playhead: playhead)
        // The pill and its countdown belong to one segment only: once the playhead is somewhere else they go,
        // and the segment is not marked as handled, so a seek back offers it again from the start.
        if let hintSegment, hintSegment != skip {
            hideHint()
            Self.logger
                .info(
                    "Playhead \(playhead, privacy: .public)s left \(hintSegment.start, privacy: .public)–\(hintSegment.end, privacy: .public)s; the pills and their countdown go"
                )
        }
        activeSkip = skip
        guard let skip, Self.key(for: skip) != handledSegmentKey, hintSegment != skip else { return }
        let skipsByItself: Bool = switch skip.kind {
        case .opening: settings.skipsOpenings
        case .ending: settings.skipsEndings
        }
        let length = skipsByItself ? autoSkipCountdownLength : manualSkipCountdownLength
        show(
            SkipHint(
                action: .skip(skip),
                offersWatch: true,
                watchLeads: skipsByItself,
                skipsAtZero: skipsByItself,
                total: length,
                remaining: length
            ),
            for: skip
        )
        Self.logger
            .info(
                "Offering the \(String(describing: skip.kind), privacy: .public) skip with a \(length, privacy: .public)s countdown"
            )
    }

    /// Puts a hint on screen and starts its countdown, when it has one.
    ///
    /// Idempotent by construction: ``updateSkip(for:)`` only calls this for a segment that is not the one
    /// already showing, so a poll cannot restart the countdown.
    private func show(_ hint: SkipHint, for segment: SkipTimecode?) {
        self.hint = hint
        hintSegment = segment
        startCountdown()
    }

    /// Advances the countdown while the picture plays and acts when it reaches zero.
    ///
    /// The loop wakes on wall time but only steps while the player is playing, so pausing the picture freezes
    /// the ring exactly where it is and resuming carries on from there. Everything happens on the main actor;
    /// the step is a hundredth-of-a-second-scale decrement matching ``countdownStep``.
    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        guard hint?.total != nil else { return }
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.countdownTick)
                guard !Task.isCancelled, let self, hint?.total != nil else { return }
                // A frozen ring is the honest reading of a paused picture: the offer has not moved on, so the
                // countdown does not either.
                guard player.timeControlStatus == .playing else { continue }
                guard let remaining = hint?.remaining else { return }
                let next = remaining - Self.countdownStep
                if next <= 0 {
                    expireHint()
                    return
                }
                hint?.remaining = next
            }
        }
    }

    /// The countdown reached zero: does what the pill promised, then gets out of the way.
    private func expireHint() {
        guard let hint else { return }
        handledSegmentKey = hintSegment.map(Self.key(for:))
        // With the setting off the countdown is an offer, not a decision: it runs out, both pills go, and the
        // picture stays exactly where it is.
        guard hint.skipsAtZero else {
            hideHint()
            Self.logger.info("Countdown finished; the offer went away without skipping")
            return
        }
        switch hint.action {
        case let .skip(skip):
            seekPast(skip)
            activeSkip = nil
            hideHint()
            // Skipping the credits lands on the end of the file. With autoplay on, the next episode is started
            // by that end event, so an offer would only compete with it; with autoplay off the credits stop
            // the picture, and what the viewer wants next is the following episode.
            if case .ending = skip.kind, request.nextEpisode != nil, !settings.autoplaysNextEpisode {
                show(
                    SkipHint(
                        action: .nextEpisode,
                        offersWatch: false,
                        watchLeads: false,
                        skipsAtZero: false,
                        total: nil,
                        remaining: nil
                    ),
                    for: nil
                )
                Self.logger.info("Countdown finished; skipped the ending and offered the next episode")
            } else {
                Self.logger
                    .info(
                        "Countdown finished; skipped the \(String(describing: skip.kind), privacy: .public) segment"
                    )
            }
        case .nextEpisode:
            hideHint()
        }
    }

    /// Takes the hint and its countdown off the screen without remembering the segment as handled.
    func hideHint() {
        countdownTask?.cancel()
        countdownTask = nil
        hint = nil
        hintSegment = nil
    }

    /// Stable identity of a segment, used to remember that its hint was dismissed.
    static func key(for skip: SkipTimecode) -> String {
        switch skip.kind {
        case .opening: "opening-\(skip.start)-\(skip.end)"
        case .ending: "ending-\(skip.start)-\(skip.end)"
        }
    }
}
