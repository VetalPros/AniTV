import AniLibertyKit
import AVFoundation
import Foundation

/// Builds the `externalMetadata` the system's «Сведения» sheet and the TV app use to describe a stream.
///
/// Everything the sheet shows comes from the release the detail screen already holds (``PlaybackInfo``): the
/// player never asks the service for anything.
///
/// **What the sheet really draws** (checked on the simulator, recorded in `docs/api-notes.md`): the heading is
/// `.iTunesMetadataTrackSubTitle`, the body is `.commonIdentifierDescription`, and the metadata line is built
/// from `.quickTimeMetadataGenre`, `.commonIdentifierCreationDate` and `.iTunesMetadataContentRating`, followed
/// by the asset's own duration and its HD badge. `.commonIdentifierTitle` is *not* drawn in the sheet — it is
/// the title of the transport bar's strip — and year, episode count, release date, track number, creator and a
/// dozen other identifiers are swallowed silently. That is why the year and the episode count travel inside the
/// value of the creation-date item: the sheet prints values, not labels.
enum PlayerMetadata {
    /// Items for `AVPlayerItem.externalMetadata`.
    ///
    /// Without ``PlaybackInfo`` (a host that has no release) the sheet keeps the shape it had before: the
    /// stream being played stands in for the description.
    ///
    /// - Parameters:
    ///   - request: What the player was asked to play.
    ///   - quality: Stream actually playing, used only as the fallback description.
    /// - Returns: The metadata of the item.
    static func items(for request: PlaybackRequest, quality: StreamQuality) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = [
            item(.commonIdentifierTitle, request.releaseTitle),
            item(.iTunesMetadataTrackSubTitle, subtitle(for: request)),
        ]
        if let info = request.info {
            if !info.synopsis.isEmpty {
                items.append(item(.commonIdentifierDescription, info.synopsis))
            }
            items.append(contentsOf: rowItems(for: info))
        } else {
            items.append(item(.commonIdentifierDescription, "\(quality.rawValue)p · HLS"))
        }
        return items
    }

    /// «5 эпизод · Пробуждение»: the ordinal and the episode's own title, in the app's language.
    ///
    /// - Parameter request: What the player was asked to play.
    /// - Returns: The line the sheet prints as its heading.
    static func subtitle(for request: PlaybackRequest) -> String {
        "\(request.episode.ordinal) \(String(localized: "detail.episodeLabel")) · \(request.episodeTitle)"
    }

    /// The metadata line under the description: genres, then the year with the episode count, then the rating.
    ///
    /// Each piece is written only when the release carries it, so a release without a year simply has a shorter
    /// line instead of an empty dot.
    ///
    /// - Parameter info: Release facts of the playing episode.
    /// - Returns: One item per piece that has a value.
    static func rowItems(for info: PlaybackInfo) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []
        if !info.genres.isEmpty {
            items.append(item(.quickTimeMetadataGenre, info.genres.joined(separator: ", ")))
        }
        if let year = info.year {
            items.append(item(.commonIdentifierCreationDate, String(year)))
        }
        if let rating = info.rating {
            items.append(item(.iTunesMetadataContentRating, rating.formatted(.number.precision(.fractionLength(1)))))
        }
        return items
    }

    /// One string item, in the language the app draws it in.
    private static func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.extendedLanguageTag = "ru"
        return item
    }
}
