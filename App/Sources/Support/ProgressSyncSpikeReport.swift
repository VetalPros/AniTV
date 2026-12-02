import Foundation
import os

/// Append-only record of one ``ProgressSyncSpike`` run.
///
/// The token lives in the simulator's Keychain, where nothing outside the app can read it, so the run has to
/// happen inside the app and explain itself from the inside: every line is mirrored to `os.Logger` and written
/// to `Documents/progress-sync-spike.log`, which `xcrun simctl get_app_container` makes readable from this Mac.
/// A line never carries the session token.
actor ProgressSyncSpikeReport {
    /// File name inside the app's Documents directory.
    static let fileName = "progress-sync-spike.log"

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "ProgressSpike")

    private let url: URL?
    private var buffer = Data()

    /// Creates the report and removes the file of a previous run.
    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        url = documents?.appendingPathComponent(Self.fileName)
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Appends one line. Newlines inside `text` are escaped so one call stays one line.
    ///
    /// - Parameter text: What the run observed; already formatted by the caller.
    func line(_ text: String) {
        let flattened = text
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "\\n")
        let entry = "\(Self.stamp()) | \(flattened)"
        buffer.append(Data((entry + "\n").utf8))
        Self.logger.notice("\(entry, privacy: .public)")
        flush()
    }

    /// Appends a section header, which makes the log readable next to the numbered questions.
    ///
    /// - Parameter title: Section name.
    func section(_ title: String) {
        line("=== \(title) ===")
    }

    /// Full path of the log, for the shell recipe that reads it back.
    nonisolated static var location: String {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return documents?.appendingPathComponent(fileName).path ?? "\(fileName) (Documents unavailable)"
    }

    private func flush() {
        guard let url else {
            return
        }
        try? buffer.write(to: url, options: .atomic)
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }
}
