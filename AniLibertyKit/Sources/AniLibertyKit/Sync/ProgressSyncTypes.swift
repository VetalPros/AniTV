import Foundation

/// One progress record the sync layer has to deliver to the account.
///
/// The queue keys everything by the episode identifier and keeps only the newest value per
/// episode, so a viewer who seeks around produces one pending record instead of dozens.
public struct ProgressSyncUpdate: Sendable, Equatable {
    /// Identifier of the release episode, matching `Episode.id` and `release_episode_id`.
    public let episodeID: UUID
    /// Position in seconds from the start of the episode.
    public let position: Double
    /// Whether the episode is finished.
    public let isWatched: Bool

    /// Creates an update.
    ///
    /// - Parameters:
    ///   - episodeID: Identifier of the release episode.
    ///   - position: Position in seconds.
    ///   - isWatched: Whether the episode is finished; `false` by default.
    public init(episodeID: UUID, position: Double, isWatched: Bool = false) {
        self.episodeID = episodeID
        self.position = position
        self.isWatched = isWatched
    }

    /// Creates an update from the wire type, when its identifier is a real UUID.
    ///
    /// The service keys progress by the episode UUID, so a wire identifier that does not parse is
    /// not a record this queue can deliver.
    ///
    /// - Parameter update: One element of ``WatchTimecodeUpdate``.
    public init?(_ update: WatchTimecodeUpdate) {
        guard let episodeID = UUID(uuidString: update.releaseEpisodeID) else {
            return nil
        }
        self.init(episodeID: episodeID, position: update.time, isWatched: update.isWatched)
    }
}

/// What ``ProgressSyncQueue`` is doing right now.
///
/// The state is a snapshot for the settings screen and for the «нужен вход» banner; a caller
/// reads it with `await queue.currentState` or receives it through the optional state handler.
public enum ProgressSyncState: Sendable, Equatable {
    /// Nothing is pending and no request is in flight.
    case idle
    /// One write request is in flight.
    case sending
    /// ``ProgressSyncQueue/pause()`` was called; pending records are kept.
    case paused
    /// The account refused the write with `403`, or there is no session token at all.
    ///
    /// The queue keeps every pending record and stays stopped until ``ProgressSyncQueue/resume()``
    /// is called after a successful sign-in.
    case awaitingSignIn
    /// The queue is waiting before it can send again: a retry pause, a `429` hold, the ten-second
    /// per-episode window or the rate limiter.
    case backoff(until: Date)
}

/// Persistence domain of the progress queue.
///
/// `UserDefaults` is thread-safe but not `Sendable`, and an actor initializer cannot take a
/// non-`Sendable` value from the caller. This wrapper states the promise once, exactly like the
/// kit's internal `DefaultsBox`, so the domain can be injected the way
/// ``PlaybackProgressStore`` injects its own.
public struct ProgressSyncStorage: @unchecked Sendable {
    /// The injected domain.
    let defaults: UserDefaults

    /// Creates a storage wrapper.
    ///
    /// - Parameter defaults: Domain to persist into — `.standard` in the app, a throwaway suite in
    ///   tests.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }
}

/// Failure of the reading and merging side of the sync layer.
public enum ProgressSyncError: Error, Sendable, Equatable, LocalizedError {
    /// No session token is stored, so the service cannot be asked about the account.
    case notSignedIn
    /// The service answered with a non-2xx HTTP status.
    case httpStatus(Int)
    /// The read failed before an HTTP answer arrived.
    case transport(String)
    /// The task was cancelled.
    case cancelled

    /// Human-readable English description, suitable for logs.
    public var errorDescription: String? {
        switch self {
        case .notSignedIn:
            "No account is signed in."
        case let .httpStatus(status):
            "The server responded with HTTP status \(status)."
        case let .transport(details):
            "The request failed: \(details)."
        case .cancelled:
            "The request was cancelled."
        }
    }
}

extension ProgressSyncError {
    /// Maps a client failure onto the sync layer's error type.
    ///
    /// - Parameter error: Failure thrown by ``AniLibertyClient``.
    init(_ error: AniLibertyError) {
        switch error {
        case let .httpStatus(status):
            // The service never answers 401; a 403 is its "not signed in" and the caller's
            // "нужен вход" is the same state for both reads and writes.
            self = status == 403 ? .notSignedIn : .httpStatus(status)
        case .cancelled:
            self = .cancelled
        case .invalidURL, .decoding, .network, .otpNotAccepted:
            self = .transport(error.errorDescription ?? "Unknown transport failure")
        }
    }
}

/// What one ``ProgressHistorySync/syncFromHistory()`` call changed.
public struct ProgressHistoryMergeResult: Sendable, Equatable {
    /// Records written into the local store.
    public let applied: Int
    /// Records the local store already had at least as fresh.
    public let unchanged: Int
    /// History entries that could not be turned into a record (a missing episode or release).
    public let skipped: Int
    /// Pages the service answered, one per status filter.
    public let pages: Int

    /// Creates a result.
    ///
    /// - Parameters:
    ///   - applied: Records written into the local store.
    ///   - unchanged: Records left untouched.
    ///   - skipped: Entries that could not be merged.
    ///   - pages: Pages the service answered.
    public init(applied: Int, unchanged: Int, skipped: Int, pages: Int) {
        self.applied = applied
        self.unchanged = unchanged
        self.skipped = skipped
        self.pages = pages
    }

    /// Number of history entries the call looked at.
    public var considered: Int {
        applied + unchanged + skipped
    }
}
