@testable import AniLibertyKit
import Testing

/// What the player asks the television for, decided away from AVKit.
///
/// The owner's report that started this: «Согласовать частоту кадров» is on on his Apple TV, other apps switch
/// the screen, AniTV never has. The request itself is a value decision — measure, normalise, or say nothing —
/// and those answers are pinned here; whether the display honours them can only be confirmed on a device.
@Suite("Display mode decision")
struct DisplayModeDecisionTests {
    @Test("A measured film rate asks for the broadcast rate it belongs to")
    func measuredFilmRateAsksForItsBroadcastRate() {
        // 23.974 fps is what an AniLiberty 1080p stream actually measures; the television takes 23.976.
        #expect(
            DisplayModeDecision.make(
                frameRate: 23.974428,
                matchesDisplayFrameRate: true,
                hasRequest: false,
                isMeasuring: false
            ) == .ask(refreshRate: 23.976)
        )
    }

    @Test(
        "Every broadcast family is asked for by its own rate",
        arguments: [(25.0 as Float, 25.0 as Float), (59.94, 59.94), (50.0, 50.0), (29.97, 29.97)]
    )
    func asksForEachBroadcastRate(measured: Float, expected: Float) {
        #expect(
            DisplayModeDecision.make(
                frameRate: measured,
                matchesDisplayFrameRate: true,
                hasRequest: false,
                isMeasuring: false
            ) == .ask(refreshRate: expected)
        )
    }

    @Test("No video track withdraws the request instead of asking for anything")
    func missingTrackWithdraws() {
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: false
            ) == .withdraw
        )
        // Even with nothing on the screen the answer is "take it back": the caller may be looking at a
        // request AVKit made, or one this app made for the previous item.
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: true,
                hasRequest: false,
                isMeasuring: false
            ) == .withdraw
        )
    }

    @Test("A track whose rate maps to nothing leaves the screen alone")
    func unmappableRateWithdraws() {
        #expect(
            DisplayModeDecision.make(
                frameRate: 0,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: false
            ) == .withdraw
        )
        #expect(
            DisplayModeDecision.make(
                frameRate: 12.5,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: false
            ) == .withdraw
        )
    }

    @Test("With the switch off, nothing is written and an earlier request is taken back")
    func switchOffWritesNoRequest() {
        // The owner's switch: no request may be made, whatever the track says.
        #expect(
            DisplayModeDecision.make(
                frameRate: 23.974428,
                matchesDisplayFrameRate: false,
                hasRequest: false,
                isMeasuring: false
            ) == .none
        )
        // Flipped off while a request is on the screen: it has to go, not stay until the next episode.
        #expect(
            DisplayModeDecision.make(
                frameRate: 23.974428,
                matchesDisplayFrameRate: false,
                hasRequest: true,
                isMeasuring: false
            ) == .withdraw
        )
    }

    /// Measured from the owner's Apple TV, 2026-12-01: on an episode change the request was dropped while the
    /// new item was still being read, the television switched back to its own mode and then forward again —
    /// two black flashes for one episode change. The standing request has to survive the measurement.
    @Test("A new item that is still being measured leaves the screen as it is")
    func measuringKeepsTheStandingRequest() {
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: true,
                hasRequest: true,
                isMeasuring: true
            ) == .none
        )
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: true,
                hasRequest: false,
                isMeasuring: true
            ) == .none
        )
        // The viewer's switch is stronger than any measurement in flight.
        #expect(
            DisplayModeDecision.make(
                frameRate: nil,
                matchesDisplayFrameRate: false,
                hasRequest: true,
                isMeasuring: true
            ) == .withdraw
        )
    }

    /// ADR 0059: the owner's Apple TV rebooted when a mode switch landed in the middle of an episode change, so
    /// a request is never written while the player is between two items or while the screen is already
    /// switching. Both states can hold at once, and neither loses the request: the caller asks again later.
    @Test("Nothing is written while the item is being replaced or a switch is running")
    func blockedWritesAnswerNothing() {
        let blocks: [DisplayWriteBlock] = [.replacingItem, .switchingMode, [.replacingItem, .switchingMode]]
        for block in blocks {
            // A measured rate that would otherwise be asked for.
            #expect(
                DisplayModeDecision.make(
                    frameRate: 23.974428,
                    matchesDisplayFrameRate: true,
                    hasRequest: true,
                    isMeasuring: false,
                    blockedBy: block
                ) == .none
            )
            // A request that would otherwise be taken back: a withdraw is a mode switch as well.
            #expect(
                DisplayModeDecision.make(
                    frameRate: nil,
                    matchesDisplayFrameRate: true,
                    hasRequest: true,
                    isMeasuring: false,
                    blockedBy: block
                ) == .none
            )
            // Even the viewer's switch waits for the road to clear instead of writing mid-replacement.
            #expect(
                DisplayModeDecision.make(
                    frameRate: 23.974428,
                    matchesDisplayFrameRate: false,
                    hasRequest: true,
                    isMeasuring: false,
                    blockedBy: block
                ) == .none
            )
        }
    }
}
