import Foundation

/// The authenticated user's own score for a release.
///
/// Returned by the release rating endpoints. `score` is `nil` when the user has not rated
/// the release; that is a normal state, not an error.
public struct ReleaseRating: Sendable, Equatable, Decodable {
    /// Identifier of the release the rating belongs to.
    public let releaseID: Int
    /// Score in `1...10`, or `nil` when the user has not rated the release.
    public let score: Int?

    /// Keys of the payload after `.convertFromSnakeCase` has been applied.
    private enum CodingKeys: String, CodingKey {
        case releaseID = "releaseId"
        case score
    }

    /// Creates a rating value; useful for optimistic UI updates.
    ///
    /// - Parameters:
    ///   - releaseID: Identifier of the rated release.
    ///   - score: Score in `1...10`, or `nil` for «no rating».
    public init(releaseID: Int, score: Int?) {
        self.releaseID = releaseID
        self.score = score
    }
}
