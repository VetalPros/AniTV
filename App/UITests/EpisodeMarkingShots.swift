import UIKit
import XCTest

/// The frames of the episode-marking work, written straight into `.build/episode-marking/`.
///
/// A deliverable frame is 1920 × 1080, but the runner reports its canvas at 2× (3840 × 2160): the screenshot is
/// rendered once at scale 1 instead of leaving a doubled file that every reader would have to shrink. The
/// directory and the path come from this file's own location, as the settings shot suite does, so running the
/// test again rewrites the same frames in the same place.
///
/// Each write prints its path and instant, so a report can quote both instead of guessing when a frame was taken.
@MainActor
enum EpisodeMarkingShots {
    /// Renders `screenshot` at 1920 × 1080 into `.build/episode-marking/<name>.png`.
    ///
    /// - Parameters:
    ///   - screenshot: Frame captured by the runner.
    ///   - name: File name without the extension, e.g. `panel-watched`.
    static func write(_ screenshot: XCUIScreenshot, named name: String) {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let directory = repository.appendingPathComponent(".build/episode-marking", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")

        let size = CGSize(width: 1920, height: 1080)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            screenshot.image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = image.pngData() else {
            XCTFail("The frame \(name) could not be encoded")
            return
        }
        do {
            try data.write(to: url)
        } catch {
            XCTFail("The frame could not be written to \(url.path): \(error)")
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        print(
            "EPISODE_MARKING_SHOT \(url.path) \(formatter.string(from: Date()))"
                + " size=\(Int(image.size.width * image.scale))x\(Int(image.size.height * image.scale))"
        )
    }
}
