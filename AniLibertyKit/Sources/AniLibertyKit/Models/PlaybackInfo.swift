import Foundation

/// The release facts the player screen shows in the system's «Сведения» panel and in its staff tab.
///
/// The detail screen already holds every one of these — the release payload carries them — so the player never
/// asks the service for anything: the request is a compact copy of what is already on hand. A host that has no
/// release (a deep link, a test) simply passes `nil` and the panel keeps the shape it had before.
public struct PlaybackInfo: Sendable, Equatable {
    /// One credit, as the staff tab draws it: an avatar or a letter, the nickname and the role.
    public struct Member: Sendable, Equatable, Identifiable {
        /// Identifier of the credit on the service.
        public let id: String
        public let nickname: String
        /// Localised role, `nil` when the service published none.
        public let role: String?
        public let avatarURL: URL?

        /// Letter drawn in the circle when there is no avatar.
        public var initial: String {
            guard let first = nickname.first else { return "?" }
            return String(first).uppercased()
        }
    }

    /// Release synopsis, line breaks normalised. Empty when the service shipped none.
    public let synopsis: String
    public let posterURL: URL?
    public let year: Int?
    /// Genres in the service's editorial order, unnamed entries dropped.
    public let genres: [String]
    /// AniLiberty's own average rating, `nil` when nobody has rated the release.
    public let rating: Double?
    /// Episodes the service announces, or the ones it published when it announces nothing.
    public let episodeCount: Int?
    public let members: [Member]

    /// Collects the facts of `release` the player shows.
    ///
    /// Every field is optional on the wire, so a missing one leaves its row out instead of printing an empty
    /// line.
    ///
    /// - Parameter release: Release being played.
    public init(release: Release) {
        synopsis = (release.description ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        posterURL = release.posterURL
        year = release.year
        genres = release.genres.compactMap(\.name).filter { !$0.isEmpty }
        rating = release.averageRating.flatMap { $0 > 0 ? $0 : nil }
        episodeCount = release.episodesTotal
            ?? (release.episodes.isEmpty ? nil : release.episodes.count)
        members = release.members.compactMap { member in
            guard !member.nickname.isEmpty else { return nil }
            return Member(
                id: member.id,
                nickname: member.nickname,
                role: member.roleTitle,
                avatarURL: member.avatarURL
            )
        }
    }

    /// Whether the staff tab has anything to show.
    public var hasMembers: Bool {
        !members.isEmpty
    }
}
