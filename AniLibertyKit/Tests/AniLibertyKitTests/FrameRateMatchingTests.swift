@testable import AniLibertyKit
import Testing

/// Turning a measured frame rate into one the television knows. AniLiberty's MPEG-TS playlist carries no
/// `FRAME-RATE`, so the player measures, the measurement drifts, and only the standard rates are usable.
@Suite("Frame-rate matching")
struct FrameRateMatchingTests {
    @Test(
        "A measurement snaps to its broadcast rate",
        arguments: [
            (23.974428 as Float, 23.976 as Float),
            (24.0, 24),
            (25.0, 25),
            (29.97, 29.97),
            (59.94, 59.94),
            (60.0, 60),
        ]
    )
    func snapsToBroadcastRate(measured: Float, expected: Float) {
        #expect(FrameRateMatching.refreshRate(forNominalFrameRate: measured) == expected)
    }

    @Test(
        "Unusable or distant measurements leave the display alone",
        arguments: [0, -1, Float.nan, Float.infinity, 23.0, 27.5] as [Float]
    )
    func rejectsUnusableRates(measured: Float) {
        #expect(FrameRateMatching.refreshRate(forNominalFrameRate: measured) == nil)
    }
}
