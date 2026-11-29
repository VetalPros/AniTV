import XCTest

/// The stream's own position, read from the system transport bar.
///
/// Kept out of the test class body so the class stays within the lint limit, like the hint helpers in
/// `PlayerSkipUITests`. Both the capture and its resume check depend on how far the stream has really
/// played, not on how long the test slept: the simulator advances playback slower than real time.
@MainActor
extension ReadmeShotsUITests {
    /// Time the system transport bar reports for the running stream, in seconds.
    func playheadSeconds(in app: XCUIApplication) -> Int? {
        let marker = element("AXElapsedTime", in: app)
        guard marker.exists else { return nil }
        let parts = marker.label.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// Waits until the stream's playhead is past `second`, revealing the transport bar to read it.
    ///
    /// The bar hides itself a few seconds after it is shown and its label is only refreshed while it is
    /// visible, so the wait runs in reveal cycles: each pass reveals the bar (retrying a dropped press),
    /// reads the position and lets the bar hide again. A stream that is slow to start is waited for;
    /// whether it moved far enough is the fact the resume entry depends on, and it is read, not assumed.
    func waitForPlayhead(in app: XCUIApplication, past second: Int, timeout: TimeInterval = 150) -> Bool {
        let marker = element("AXElapsedTime", in: app)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !marker.exists {
                XCUIRemote.shared.press(.select)
                _ = UITestWait.until(2) { marker.exists }
            }
            if let played = playheadSeconds(in: app), played >= second {
                return true
            }
            Thread.sleep(forTimeInterval: 4)
        }
        return false
    }
}
