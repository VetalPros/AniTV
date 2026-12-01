import XCTest

/// Queries, frames and screen captures of ``DetailEpisodePanelUITests``, kept beside the test so the test
/// itself reads as the journey.
@MainActor
extension DetailEpisodePanelUITests {
    // MARK: Queries

    func element(identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func isFocused(identifier: String, in app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == 1 AND identifier == %@", identifier))
            .firstMatch.exists
    }

    /// Label of whatever currently holds focus — cheap, unlike walking every static text.
    func focusedLabel(in app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return "unknown" }
        return focused.label
    }

    /// Accessibility identifier of whatever currently holds focus, or `nil` when nothing does.
    func focusedIdentifier(in app: XCUIApplication) -> String? {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1")).firstMatch
        guard focused.exists else { return nil }
        return focused.identifier
    }

    // MARK: Evidence

    func attach(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Mean absolute per-channel difference between two frames inside `rect`, which is given in points on the
    /// 1920 × 1080 canvas; the screenshots come back at the simulator's own scale.
    func difference(_ first: XCUIScreenshot, _ second: XCUIScreenshot, in rect: CGRect) -> Double? {
        guard let firstImage = first.image.cgImage, let secondImage = second.image.cgImage else { return nil }
        let scale = CGFloat(firstImage.width) / 1920
        let pixels = CGRect(
            x: rect.origin.x * scale,
            y: rect.origin.y * scale,
            width: rect.width * scale,
            height: rect.height * scale
        ).integral
        guard let firstPixels = pixelData(of: firstImage, in: pixels),
              let secondPixels = pixelData(of: secondImage, in: pixels),
              firstPixels.count == secondPixels.count, !firstPixels.isEmpty
        else {
            return nil
        }
        var total = 0.0
        for index in stride(from: 0, to: firstPixels.count, by: 4) {
            for channel in 0 ..< 3 {
                total += abs(Double(firstPixels[index + channel]) - Double(secondPixels[index + channel]))
            }
        }
        return total / Double(firstPixels.count / 4 * 3)
    }

    /// Raw RGBA bytes of `image` inside `rect`, given in image pixels from the top-left corner.
    func pixelData(of image: CGImage, in rect: CGRect) -> [UInt8]? {
        guard let cropped = image.cropping(to: rect) else { return nil }
        let width = cropped.width
        let height = cropped.height
        guard width > 0, height > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return data
    }

    /// Keeps the frame where the report can point at it: a screen capture on disk next to the test result.
    func save(screenshot: XCUIScreenshot, as name: String) {
        let url = URL(fileURLWithPath: evidenceDirectory).appendingPathComponent("anitv-\(name).png")
        do {
            try screenshot.pngRepresentation.write(to: url)
            print("EPISODE_PANEL shot=\(url.path)")
        } catch {
            XCTFail("The panel frame could not be written to \(url.path): \(error)")
        }
    }
}
