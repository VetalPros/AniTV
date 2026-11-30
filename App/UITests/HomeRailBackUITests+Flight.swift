import UIKit
import XCTest

/// A focused card read into values. A tuple alias keeps the helpers' signatures on one line.
private typealias RailFocusPoint = (frame: CGRect, label: String)

/// Frames of the return itself: the flight must show no focus effect where focus waits.
///
/// ADR 0056 parks focus beside the strip while the return scrolls, because a focused card vetoes the scroll. On the
/// owner's television the parked view drew a small white oval — the platform's focus platter around a 2×2 pt button.
/// A behaviour test cannot see a glow, so this test keeps the pixels: it walks twelve cards away, presses Menu,
/// takes screen captures while the strip travels, and counts near-white pixels in the box above the rail where the
/// oval used to be. The same frames are written to `/tmp/anitv-rail-glow-*.png` for the owner.
///
/// The flight is stretched (`-uiTestingRailReturnScale`) because a screen capture costs about a second here and the
/// production quarter-second would be over before the first frame existed; the app multiplies its animation and its
/// waits by the same factor, so the return itself, its anchors and its focus writes are unchanged.
@MainActor
extension HomeRailBackUITests {
    /// How many cards the walk covers before Menu: past the lazy window's first page, so the return is the long one.
    private var flightWalkDistance: Int {
        12
    }

    /// How much the test stretches the flight, so a screen capture lands inside a return a viewer sees in a quarter
    /// of a second.
    private var flightStretch: Double {
        60
    }

    /// Luminance above which a pixel counts as the focus effect's near-white. The background under the oval measures
    /// 0.09; the platter measured 1.0 at its centre.
    private var brightThreshold: Double {
        0.55
    }

    func testTheReturnHomeDrawsNoFocusEffect() throws {
        continueAfterFailure = false
        let app = launch([
            UITestLaunchArguments.resetSettings,
            railProbe,
            "-uiTestingRailReturnScale",
            String(Int(flightStretch)),
        ])
        XCTAssertTrue(waitForLatestRail(in: app), "The «Самое актуальное» rail never appeared with cards")
        XCTAssertTrue(
            focusStartOfRail(latestCard, in: app),
            "Focus never settled on the first card of «Самое актуальное»"
        )
        let first = try XCTUnwrap(focusedCard(latestCard, in: app), "No card holds focus to start from")
        let start = (frame: first.frame, label: first.label)
        let railFrame = element(latestRail, in: app).frame
        // Where the parked focus's oval sat: above the rail, left of the title's first glyph, sized for the ~113×50 pt
        // platter the effect drew around the 1 pt anchor.
        let watched = CGRect(x: railFrame.minX + 40, y: railFrame.minY - 78, width: 88, height: 58)
        let window = app.windows.firstMatch.frame
        print("RAIL-GLOW rail=\(railFrame) start=«\(start.label)» \(start.frame) watched=\(watched)")

        guard let reached = walkAway(in: app, from: start) else { return }
        print("RAIL-GLOW walked=\(flightWalkDistance) focus=«\(reached.label)» \(reached.frame)")
        XCTAssertNotEqual(reached.label, start.label, "The walk stayed on the first card")
        captureFlight(XCUIScreen.main.screenshot(), named: "rail-glow-00-rest")

        let pressed = Date()
        XCUIRemote.shared.press(.menu)
        let flight = sampleFlight(in: app, watched: watched, window: window, pressed: pressed)
        // The wait grows with the stretch: the return itself is a constant quarter of a second, but this launch runs it
        // `flightStretch` times slower, and a fixed four seconds would expire while the strip is still travelling.
        let returned = UITestWait.until(returnTimeout + 0.25 * flightStretch) {
            guard let focused = self.focusedCard(self.latestCard, in: app) else { return false }
            return focused.label == start.label && abs(focused.frame.minX - start.frame.minX) <= 2
        }
        let landed = focusedCard(latestCard, in: app)
        let finalShot = XCUIScreen.main.screenshot()
        captureFlight(finalShot, named: "rail-glow-99-landed")
        let finalBright = brightPixels(in: finalShot, region: watched, window: window)
        print(
            "RAIL-GLOW landed=\(landed.map { "«\($0.label)» \($0.frame)" } ?? "none")"
                + " bright=\(finalBright) samples=[\(flight.samples.joined(separator: "; "))]"
        )

        XCTAssertTrue(
            flight.glowing.isEmpty,
            "The parked focus drew a near-white effect above the rail during the return:"
                + " \(flight.glowing.joined(separator: " | ")); all samples:"
                + " \(flight.samples.joined(separator: "; "))"
        )
        XCTAssertTrue(returned, "Menu did not bring the rail back to its first card: \(focusDescription(in: app))")
        XCTAssertEqual(landed?.label, start.label, "Menu landed on the wrong card")
        XCTAssertEqual(
            landed?.frame.minX ?? .nan,
            start.frame.minX,
            accuracy: frameTolerance,
            "The first card did not come back to its start frame"
        )
    }

    /// Walks `flightWalkDistance` cards to the right, proving every press by the focus moving.
    private func walkAway(in app: XCUIApplication, from start: RailFocusPoint) -> RailFocusPoint? {
        var reached = start
        for step in 1 ... flightWalkDistance {
            guard let moved = pressRight(
                latestCard,
                in: app,
                from: reached.frame,
                previousLabel: reached.label,
                retries: 3
            ) else {
                XCTFail("Right press #\(step) never moved focus off \(reached.frame)")
                return nil
            }
            reached = moved
        }
        return reached
    }

    /// Takes a screen capture per turn until the stretched flight is over, and counts the near-white pixels above
    /// the rail in each one.
    ///
    /// - Returns: One line per capture, and the captures that showed the parked focus's platter.
    private func sampleFlight(
        in app: XCUIApplication,
        watched: CGRect,
        window: CGRect,
        pressed: Date
    ) -> (samples: [String], glowing: [String]) {
        var samples: [String] = []
        var glowing: [String] = []
        for index in 1 ... 12 {
            let shot = XCUIScreen.main.screenshot()
            let taken = Date().timeIntervalSince(pressed)
            let bright = brightPixels(in: shot, region: watched, window: window)
            captureFlight(shot, named: String(format: "rail-glow-%02d", index))
            let line = String(format: "t=%.2f", taken) + " bright=\(bright) " + focusProbe(in: app)
            samples.append(line)
            if bright != 0 {
                glowing.append(line)
            }
            print(String(format: "RAIL-GLOW shot=%02d", index) + " " + line)
            if taken > 0.25 * flightStretch + 1 {
                break
            }
        }
        return (samples, glowing)
    }

    /// What holds focus right now and, for anything focused, how large its box is: a glow belongs to a focused
    /// view, so a focused element with a non-zero frame is the suspect.
    private func focusProbe(in app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1"))
            .allElementsBoundByIndex
        guard !focused.isEmpty else { return "focus=none" }
        return "focus=" + focused.map { element in
            let identifier = element.identifier.isEmpty ? "unnamed" : element.identifier
            let empty = element.frame.size == .zero ? "[zero]" : ""
            return identifier + empty + String(describing: element.frame)
        }.joined(separator: "|")
    }

    /// Near-white pixels inside `region` (in app points) of one screen capture: the focus effect's own signature.
    ///
    /// The capture is cut down to the watched box before it is read: the full 4K frame is 33 MB, and copying it for
    /// every sample made the loop slower than the flight it was photographing.
    private func brightPixels(in screenshot: XCUIScreenshot, region: CGRect, window: CGRect) -> Int {
        guard let cgImage = screenshot.image.cgImage, window.width > 0 else { return -1 }
        let scale = CGFloat(cgImage.width) / window.width
        let box = CGRect(
            x: region.minX * scale,
            y: region.minY * scale,
            width: region.width * scale,
            height: region.height * scale
        ).integral
        guard let cropped = cgImage.cropping(to: box) else { return -1 }
        let width = cropped.width
        let height = cropped.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return -1 }
        var bright = 0
        for index in stride(from: 0, to: width * height * 4, by: 4) {
            let luminance = (0.2126 * Double(pixels[index])
                + 0.7152 * Double(pixels[index + 1])
                + 0.0722 * Double(pixels[index + 2])) / 255
            if luminance > brightThreshold {
                bright += 1
            }
        }
        return bright
    }

    /// Keeps the frame in the test report, writes the PNG under `/tmp` for the owner's eyes and copies the same
    /// bytes into `.build/shots`, which the other UI tests already use.
    private func captureFlight(_ screenshot: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let data = screenshot.pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "/tmp/anitv-\(name).png"))
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(".build/shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
