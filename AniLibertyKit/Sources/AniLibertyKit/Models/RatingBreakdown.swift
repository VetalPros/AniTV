import Foundation

/// Vote counts per score from the `rating.distribution` object.
///
/// The service keys the distribution by score as **strings** (`"1"` … `"10"`) and normally
/// sends all ten keys. Decoding stays tolerant: unknown keys are ignored and a missing score
/// reads as zero. The raw dictionary is deliberately not public — the UI asks for one score
/// and gets a number, so no screen can end up walking stringly-typed keys.
public struct RatingBreakdown: Sendable, Equatable, Decodable {
    /// Scores the service reports, lowest first.
    public static let possibleScores = 1 ... 10

    private let counts: [Int: Int]

    /// Number of votes for `score`; `0` for anything outside ``possibleScores``.
    ///
    /// - Parameter score: Score from `1` to `10`.
    /// - Returns: Votes that gave exactly this score.
    public func count(for score: Int) -> Int {
        counts[score] ?? 0
    }

    /// Total number of votes in the breakdown.
    public var totalCount: Int {
        counts.values.reduce(0, +)
    }

    /// `true` when no score has a vote yet.
    public var isEmpty: Bool {
        totalCount == 0
    }

    /// Decodes the stringly-keyed distribution, never failing the whole release.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        // A distribution that does not fit costs the screen one chart, not the release: fall
        // back to an empty breakdown rather than throwing.
        let raw = (try? container.decode([String: Int].self)) ?? [:]
        counts = raw.reduce(into: [:]) { counts, entry in
            guard let score = Int(entry.key), Self.possibleScores.contains(score) else {
                return
            }
            counts[score] = entry.value
        }
    }
}
