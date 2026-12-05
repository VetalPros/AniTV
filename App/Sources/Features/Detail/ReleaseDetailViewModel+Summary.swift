import AniLibertyKit
import Foundation

/// The one-line facts the release screen prints under the title: how much there is to watch, and which genres.
///
/// Kept beside the model instead of inside it because it is presentation arithmetic over the loaded
/// ``Release`` — the request, the progress and the playback decisions live in
/// `ReleaseDetailViewModel.swift`.
extension ReleaseDetailViewModel {
    /// Parts of the one-line summary under the title: available episodes, their total length and the
    /// announced average episode length.
    ///
    /// This describes the release, not the viewer: the first number is how many episodes the service
    /// exposes, the second how many it announces. A part with no data behind it is left out entirely
    /// instead of becoming a dash.
    var metaSummaryParts: [String] {
        guard let release else { return [] }
        var parts: [String] = []

        let available = release.episodes
        if !available.isEmpty {
            let total = release.episodesTotal ?? available.count
            parts.append(
                String(format: String(localized: "detail.meta.episodes"), Int64(available.count), Int64(total))
            )
            if let seconds = availableViewingSeconds(
                available,
                averageMinutes: release.averageDurationOfEpisode
            ) {
                let totalMinutes = Int(seconds / 60)
                let hours = totalMinutes / 60
                let minutes = totalMinutes % 60
                if hours > 0 {
                    parts.append(
                        String(format: String(localized: "detail.meta.watchHours"), Int64(hours), Int64(minutes))
                    )
                } else if totalMinutes > 0 {
                    parts.append(
                        String(format: String(localized: "detail.meta.watchMinutes"), Int64(totalMinutes))
                    )
                }
            }
        }

        if let perEpisode = release.averageDurationOfEpisode, perEpisode > 0 {
            parts.append(
                String(format: String(localized: "detail.meta.perEpisode"), Int64(perEpisode))
            )
        }
        return parts
    }

    /// Genres as one line, the way the site draws them under the title.
    var genreLine: String {
        genres.compactMap(\.name).joined(separator: " · ")
    }

    /// Total length of the episodes the detail endpoint exposes.
    ///
    /// Sums their own durations; when none are published, multiplies the announced average by the
    /// number of episodes. Partial duration data is still better than no number, and a release with
    /// neither gets no time part at all.
    private func availableViewingSeconds(_ available: [Episode], averageMinutes: Int?) -> Double? {
        let durations = available.compactMap(\.duration).filter { $0 > 0 }
        if durations.count == available.count, !durations.isEmpty {
            return durations.reduce(0, +)
        }
        if let averageMinutes, averageMinutes > 0 {
            return Double(available.count * averageMinutes * 60)
        }
        return durations.isEmpty ? nil : durations.reduce(0, +)
    }
}
