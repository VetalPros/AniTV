import Foundation

/// Reads the account's viewing history and merges it into the local progress store.
///
/// The shape of one call, once per activation of the app or the profile screen (the caller owns
/// that timing — this type keeps no timer and no "already synced" flag):
///
/// 1. read the session token, or fail with ``ProgressSyncError/notSignedIn``;
/// 2. read **two** pages of `views/history`, `f[status]=unwatched` and `f[status]=watched`, 20 entries
///    each. Two requests rather than one because the status filters are disjoint: the unwatched page
///    carries the resume positions, and the watched page is the only way to learn that an episode
///    finished (`is_watched: true`), which must mark it finished locally too;
/// 3. upsert every entry into the injected ``PlaybackProgressStoring``.
///
/// Merge rules, all covered by tests:
///
/// * a server value is applied only when its `updated_at` is **strictly more than
///   ``tolerance`` seconds newer** than the local `updatedAt`. The service clock ran about five
///   seconds ahead of the device on 2026-12-02, so a smaller difference says nothing;
/// * the local position is never lowered: the merged record keeps `max(local, server)`;
/// * an entry **without `updated_at`** is stored with `updatedAt = .distantPast` instead of the
///   device clock. It carries no freshness, so it must not become the newest record of its release
///   and hide a real local pause;
/// * `is_watched: true` sets ``PlaybackProgress/isFinished``; it is never cleared by the history;
/// * title, poster and the episode duration come from the embedded release and episode, so no second
///   request is made;
/// * a fractional `ordinal` is **not** stored. ``PlaybackProgress/episodeOrdinal`` is an `Int`, and
///   writing `12` for the service's `12.5` special would name the wrong episode, so a non-integral
///   ordinal leaves the field `nil` instead of guessing. A whole value such as `3.0` is stored as
///   `3`.
///
/// A history entry without a parseable episode UUID or without the embedded release is skipped
/// rather than guessed at.
public struct ProgressHistorySync: Sendable {
    /// Difference below which a server timestamp is not trusted as "newer".
    public static let tolerance: TimeInterval = 30
    /// Page size of one history read.
    public static let pageLimit = 20

    private let server: any ProgressSyncServer
    private let tokens: any AuthTokenStoring
    private let progress: any PlaybackProgressStoring
    private let tolerance: TimeInterval

    /// Creates a history sync.
    ///
    /// - Parameters:
    ///   - server: The progress calls; pass the shared ``AniLibertyClient`` in the app.
    ///   - tokens: Session token store.
    ///   - progress: Local store the merged records are written into.
    ///   - tolerance: Seconds a server timestamp must lead the local one by to be trusted.
    public init(
        server: any ProgressSyncServer,
        tokens: any AuthTokenStoring,
        progress: any PlaybackProgressStoring,
        tolerance: TimeInterval = ProgressHistorySync.tolerance
    ) {
        self.server = server
        self.tokens = tokens
        self.progress = progress
        self.tolerance = tolerance
    }

    /// Reads the history and upserts what is newer into the local store.
    ///
    /// Call it once per activation; nothing inside schedules a repeat.
    ///
    /// - Returns: Counts of applied, unchanged and skipped entries.
    /// - Throws: ``ProgressSyncError`` when there is no session or the read fails.
    public func syncFromHistory() async throws -> ProgressHistoryMergeResult {
        let token = try await sessionToken()
        var applied = 0
        var unchanged = 0
        var skipped = 0
        var pages = 0

        for status in [WatchHistoryStatus.unwatched, .watched] {
            let page = try await historyPage(status: status, token: token)
            pages += 1
            for entry in page.entries {
                switch await merge(entry) {
                case .applied:
                    applied += 1
                case .unchanged:
                    unchanged += 1
                case .skipped:
                    skipped += 1
                }
            }
        }

        return ProgressHistoryMergeResult(
            applied: applied,
            unchanged: unchanged,
            skipped: skipped,
            pages: pages
        )
    }
}

private extension ProgressHistorySync {
    /// What one history entry did to the local store.
    enum MergeResult {
        case applied
        case unchanged
        case skipped
    }

    /// Reads the stored session token.
    ///
    /// - Returns: The token.
    /// - Throws: ``ProgressSyncError/notSignedIn`` when nobody is signed in.
    func sessionToken() async throws -> String {
        do {
            guard let token = try await tokens.load() else {
                throw ProgressSyncError.notSignedIn
            }
            return token
        } catch let error as ProgressSyncError {
            throw error
        } catch {
            throw ProgressSyncError.transport(String(describing: error))
        }
    }

    /// Reads one page of history and maps its failure onto the sync error type.
    ///
    /// - Parameters:
    ///   - status: Status filter.
    ///   - token: Session token.
    /// - Returns: The page.
    /// - Throws: ``ProgressSyncError`` when the read fails.
    func historyPage(status: WatchHistoryStatus, token: String) async throws -> WatchHistoryPage {
        do {
            let answer = try await server.watchHistory(
                token: token,
                period: nil,
                status: status,
                page: 1,
                limit: Self.pageLimit
            )
            return answer.value
        } catch let error as ProgressSyncError {
            throw error
        } catch let error as AniLibertyError {
            throw ProgressSyncError(error)
        } catch {
            throw ProgressSyncError.transport(String(describing: error))
        }
    }

    /// Merges one entry into the local store.
    ///
    /// - Parameter entry: One history row with its embedded episode and release.
    /// - Returns: What happened.
    func merge(_ entry: WatchHistoryEntry) async -> MergeResult {
        guard let episodeID = UUID(uuidString: entry.view.releaseEpisodeID),
              let episode = entry.releaseEpisode,
              let release = episode.release
        else {
            return .skipped
        }

        let local = await progress.progress(forReleaseAlias: release.alias, episodeID: episodeID)
        let serverUpdated = entry.view.updatedAt
        if let local {
            guard let serverUpdated,
                  serverUpdated > local.updatedAt.addingTimeInterval(tolerance)
            else {
                return .unchanged
            }
        }

        let merged = PlaybackProgress(
            releaseAlias: release.alias,
            episodeID: episodeID,
            position: max(local?.position ?? 0, max(0, entry.view.time)),
            duration: local?.duration ?? episode.duration,
            // An entry without `updated_at` carries no freshness. Stamping it with the device's
            // clock made it the newest record of its release forever, hiding a real local pause
            // from «Продолжить». It is still stored, but it never wins the date comparison.
            updatedAt: serverUpdated ?? .distantPast,
            releaseTitle: release.name?.main ?? local?.releaseTitle,
            posterURL: release.posterURL ?? local?.posterURL,
            episodeOrdinal: Self.wholeOrdinal(episode.ordinal) ?? local?.episodeOrdinal,
            isFinished: (local?.isFinished ?? false) || entry.view.isWatched
        )
        await progress.save(merged)
        return .applied
    }

    /// Turns the service's episode number into an `Int` only when that is not a lie.
    ///
    /// - Parameter ordinal: Episode number as the service sent it.
    /// - Returns: The number when it is whole and fits an `Int`, otherwise `nil`.
    static func wholeOrdinal(_ ordinal: Double) -> Int? {
        guard ordinal.isFinite,
              ordinal == ordinal.rounded(),
              ordinal >= Double(Int.min),
              ordinal <= Double(Int.max)
        else {
            return nil
        }
        return Int(ordinal)
    }
}
