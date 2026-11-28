import Foundation

/// One `[release_id, type_of_collection]` pair from the collections endpoints.
///
/// The service answers `POST` and `DELETE /accounts/users/me/collections` with a JSON array
/// whose every element is a two-item array, for example `[[10272, "WATCHING"], …]`. Keyed
/// decoding cannot express that shape, so the pair is decoded by position.
public struct CollectionMembership: Sendable, Equatable, Decodable {
    /// Identifier of the release that is in a collection.
    public let releaseID: Int
    /// Collection the release was placed into.
    public let collection: CollectionType

    /// Decodes one positional pair.
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        releaseID = try container.decode(Int.self)
        collection = try container.decode(CollectionType.self)
    }
}
