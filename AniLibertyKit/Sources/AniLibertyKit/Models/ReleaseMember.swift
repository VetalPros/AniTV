import Foundation

/// One person who worked on a release, as the detail payload returns them under `members`.
///
/// The shape is flat: the credit itself (`id`, `role`, `nickname`) plus an optional `user` object
/// that exists only when the contributor has an account on the service. Most credits have no
/// account behind them (`user` is `null`), which is why the site draws the first letter of the
/// nickname in a circle for those and the account's avatar for the rest.
///
/// Decoding is tolerant on purpose: a missing role, nickname or user never fails the release —
/// the release decoder wraps the whole array so a broken list only hides the block.
public struct ReleaseMember: Sendable, Equatable, Identifiable, Decodable {
    /// Identifier of the credit (a UUID string on the wire).
    public let id: String
    /// Role label, for example `{ "value": "voicing", "description": "Озвучка" }`.
    public let role: NamedValue?
    /// Name the credit is published under, for example `"Lupin"` or `"Гусь Борис"`.
    public let nickname: String
    /// Absolute URL of the account's avatar, when the credit has an account with a picture.
    ///
    /// Prefers the optimised thumbnail: the staff grid draws these at 140 pt, so the full-size
    /// avatar would be wasted bytes. `nil` for the anonymous credits that make up most of the list.
    public let avatarURL: URL?
    /// Identifier of the account behind the credit, when there is one.
    public let userID: Int?

    /// Keys of the credit after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case id
        case role
        case nickname
        case user
    }

    /// Shape of the `user` object: the account id and its avatar.
    private struct Account: Decodable {
        let id: Int?
        let avatar: Picture?
    }

    /// Decodes one credit, never failing on a single unusable part.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        role = try? container.decodeIfPresent(NamedValue.self, forKey: .role)
        nickname = (try? container.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        let account: Account? = (try? container.decodeIfPresent(Account.self, forKey: .user)) ?? nil
        userID = account?.id
        avatarURL = Self.avatarURL(from: account?.avatar)
    }

    /// Role as one line, preferring the service's localised label over the machine value.
    public var roleTitle: String? {
        role?.description ?? role?.value
    }

    /// One letter for the placeholder circle shown when there is no avatar.
    public var initial: String {
        guard let first = nickname.first else {
            return "?"
        }
        return String(first).uppercased()
    }

    /// Resolves the avatar, preferring the smaller optimised thumbnail the service ships.
    private static func avatarURL(from picture: Picture?) -> URL? {
        guard let picture else { return nil }
        let preferred = picture.optimized?.thumbnail
            ?? picture.thumbnail
            ?? picture.optimized?.preview
            ?? picture.preview
            ?? picture.src
        return ServiceURL.absoluteURL(from: preferred)
    }
}
