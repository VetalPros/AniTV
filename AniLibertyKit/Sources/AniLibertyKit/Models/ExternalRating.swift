import Foundation

/// A rating aggregate from an external catalogue (Shikimori or MyAnimeList).
///
/// The release payload carries the same shape under `shikimori` and `mal`. Every field is
/// optional and decodes tolerantly: a malformed link or a missing number leaves that field
/// `nil` instead of failing the whole release.
public struct ExternalRating: Sendable, Equatable, Decodable {
    /// Identifier of the title on the external service, when known.
    public let id: Int?
    /// Absolute link to the title's page on the external service.
    ///
    /// Only `http` and `https` URLs with a host are accepted. An empty string, a relative
    /// path or a malformed URL becomes `nil`, because the app opens this link in the
    /// system browser and must not resolve it against the AniLiberty site root.
    public let url: URL?
    /// Number of votes on the external service.
    public let votes: Int?
    /// Average score on the external service, on its own `1...10` scale.
    public let rating: Double?

    /// Keys of the object after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case id
        case url
        case votes
        case rating
    }

    /// Decodes an external rating, never failing on a single unusable value.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try? container.decodeIfPresent(Int.self, forKey: .id)
        let rawURL = (try? container.decodeIfPresent(String.self, forKey: .url)) ?? nil
        url = Self.absoluteURL(from: rawURL)
        votes = try? container.decodeIfPresent(Int.self, forKey: .votes)
        rating = try? container.decodeIfPresent(Double.self, forKey: .rating)
    }

    private static func absoluteURL(from raw: String?) -> URL? {
        guard let raw else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host() != nil
        else {
            return nil
        }
        return url
    }
}
