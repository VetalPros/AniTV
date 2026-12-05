import Foundation

/// Serial queue that delivers local watch progress to the account.
///
/// The service imposes three rules the queue exists for, all measured on 2026-12-02
/// (`docs/api-notes.md`): a write closer than ten seconds to the previous write of the same
/// episode is silently dropped, more than 120 wrote records a minute answer `429`, and `200` is
/// not proof that anything was stored. The queue therefore never reads the server back after a
/// write and never treats `200` as a confirmation.
///
/// Numbers, fixed here and nowhere else:
///
/// * **Ten-second window per episode** (``perEpisodeWindow``): a value enqueued inside the window is
///   kept and sent once the window has passed. A final `isWatched` flag is not special — it travels
///   with its episode, just later.
/// * **Latest value wins per episode**: the pending map holds one record per `episodeID`; a newer
///   enqueue replaces the older value. A record already in flight is not overwritten in the map — a
///   value enqueued during the request stays pending and is sent next.
/// * **Two kinds of work**: a write (`POST /views/timecodes`) and a deletion (`DELETE` on the same
///   path, which is the only way the service forgets an episode and its `is_watched` mark). The map
///   holds one intent per episode; the newest wins **across** kinds, so a deletion cancels an unsent
///   write of that episode and a write cancels an unsent deletion. A request never mixes the two;
///   the ten-second window applies to both.
/// * **One request in flight**, at most **50 records** per request (``maximumBatchSize``).
/// * **Rate limiter**: a token bucket that starts full at 50 records and refills one record every
///   **1.5 s**, i.e. a sustained **40 records a minute** — a third of the service's documented 120.
///   The first burst of 50 plus a full minute of refills (40) stays below the limit.
/// * **Retry pauses**: transport failures and 5xx answers wait 2 s, then 4, 8, 16, 32 and 60 s
///   (``retryBackoffBase``, ``retryBackoffCap``); a `429` waits for `Retry-After` when the service
///   sent one, otherwise **30 s** (``defaultRetryAfter``).
/// * **Request timeout**: every call is abandoned after **20 s** (``defaultRequestTimeout``); the
///   tvOS simulator has left progress requests in flight forever once already.
///
/// Failures:
///
/// * `403` (or a missing session token) stops the queue, keeps every pending record and reports
///   ``ProgressSyncState/awaitingSignIn``; ``resume()`` retries after sign-in.
/// * `422` drops the element the service named as invalid (the answer's `errors` keys start with
///   the element index) and sends the rest. An answer that names no element costs the first element
///   of the batch, so a poison batch cannot loop.
/// * `429`, transport failures and 5xx retry with the pauses above and keep their records.
///
/// Pending records are persisted in an injected `UserDefaults` domain under
/// ``pendingStorageKey`` with their "not sent" timestamp, so an app restart resumes where it
/// stopped. The ten-second window is deliberately in memory only: after a relaunch the first write
/// of an episode goes out immediately.
public actor ProgressSyncQueue {
    /// Gap, in seconds, below which the service silently ignores a second write of an episode.
    public static let perEpisodeWindow: TimeInterval = 10
    /// Largest number of records one request carries.
    public static let maximumBatchSize = 50
    /// Seconds the rate limiter needs to earn one more record.
    public static let recordInterval: TimeInterval = 1.5
    /// Pause after a `429` that carries no usable `Retry-After`.
    public static let defaultRetryAfter: TimeInterval = 30
    /// First pause after a transport failure or a 5xx answer.
    public static let retryBackoffBase: TimeInterval = 2
    /// Upper bound of the exponential retry pause.
    public static let retryBackoffCap: TimeInterval = 60
    /// Watchdog applied to every write request.
    public static let defaultRequestTimeout: TimeInterval = 20
    /// `UserDefaults` key holding the unsent records.
    public static let pendingStorageKey = "tv.anitv.progressSync.pending"

    let server: any ProgressSyncServer
    let tokens: any AuthTokenStoring
    let storage: ProgressSyncStorage
    let clock: any ProgressSyncClock
    let stateDidChange: (@Sendable (ProgressSyncState) -> Void)?
    let requestTimeout: TimeInterval

    var pending: [UUID: PendingEntry]
    var lastAttemptAt: [UUID: Date] = [:]
    var availableRecords: Double
    var lastRefillAt: Date
    var consecutiveFailures = 0
    var isPaused = false
    var isAwaitingSignIn = false
    var state: ProgressSyncState = .idle
    var drainTask: Task<Void, Never>?

    /// Creates a queue.
    ///
    /// - Parameters:
    ///   - server: The progress calls; pass the shared ``AniLibertyClient`` in the app.
    ///   - tokens: Session token store.
    ///   - storage: Persistence domain — `.standard` in the app, a throwaway suite in tests.
    ///   - clock: Time source; the system clock by default.
    ///   - requestTimeout: Watchdog for one write request, in seconds.
    ///   - stateDidChange: Optional observer called on every state change. It may hop to the main
    ///     actor; the queue itself never assumes one.
    public init(
        server: any ProgressSyncServer,
        tokens: any AuthTokenStoring,
        storage: ProgressSyncStorage = ProgressSyncStorage(),
        clock: any ProgressSyncClock = SystemProgressSyncClock(),
        requestTimeout: TimeInterval = ProgressSyncQueue.defaultRequestTimeout,
        stateDidChange: (@Sendable (ProgressSyncState) -> Void)? = nil
    ) {
        self.server = server
        self.tokens = tokens
        self.storage = storage
        self.clock = clock
        self.requestTimeout = requestTimeout
        self.stateDidChange = stateDidChange
        pending = Self.storedEntries(in: storage.defaults)
        lastRefillAt = clock.now()
        availableRecords = Double(Self.maximumBatchSize)
    }

    // MARK: - Public state

    /// What the queue is doing right now.
    public var currentState: ProgressSyncState {
        state
    }

    /// Number of records waiting to be delivered.
    public var pendingCount: Int {
        pending.count
    }

    /// Whether ``pause()`` is in effect.
    public var isSuspended: Bool {
        isPaused
    }

    // MARK: - Input

    /// Queues one record, replacing any older value of the same episode.
    ///
    /// A position that is not finite is ignored: it cannot be stored and would poison the batch.
    ///
    /// - Parameter update: Episode, position and the finished flag.
    public func enqueue(_ update: ProgressSyncUpdate) {
        guard update.position.isFinite else {
            return
        }
        store([update], at: clock.now())
        persist()
        startDrainIfPossible()
    }

    /// Queues a batch atomically: no write can overtake another element of the same call.
    ///
    /// - Parameter updates: Records to queue; later elements win over earlier ones of the same episode.
    public func enqueue(contentsOf updates: [ProgressSyncUpdate]) {
        guard !updates.isEmpty else {
            return
        }
        store(updates, at: clock.now())
        persist()
        startDrainIfPossible()
    }

    /// Queues a stored playback record.
    ///
    /// The finished flag is taken from ``PlaybackProgress/isFinished``, so a player that marks the
    /// last position as finished sends the same flag the service calls `is_watched`.
    ///
    /// - Parameter progress: Value the player just wrote locally.
    public func enqueue(_ progress: PlaybackProgress) {
        enqueue(
            ProgressSyncUpdate(
                episodeID: progress.episodeID,
                position: progress.position,
                isWatched: progress.isFinished
            )
        )
    }

    /// Queues the removal of an episode's record on the account.
    ///
    /// The service forgets progress — and the `is_watched` mark with it — only through
    /// `DELETE /views/timecodes`, so unmarking an episode is a deletion rather than a write of a
    /// zero position. The deletion replaces any pending value of the same episode, and a later
    /// ``enqueue(_:)`` replaces the deletion: the queue keeps one intent per episode, the newest.
    ///
    /// - Parameter episodeID: Episode whose record should disappear.
    public func enqueueDeletion(of episodeID: UUID) {
        enqueueDeletions(of: [episodeID])
    }

    /// Queues the removal of several episodes at once, atomically.
    ///
    /// - Parameter episodeIDs: Episodes whose record should disappear; duplicates collapse to one.
    public func enqueueDeletions(of episodeIDs: [UUID]) {
        guard !episodeIDs.isEmpty else {
            return
        }
        storeDeletions(episodeIDs, at: clock.now())
        persist()
        startDrainIfPossible()
    }

    // MARK: - Control

    /// Stops sending until ``resume()``.
    ///
    /// Pending records stay in the queue and in the persistence domain. A request already in flight
    /// is cancelled and its records are put back.
    public func pause() {
        isPaused = true
        setState(.paused)
        drainTask?.cancel()
    }

    /// Resumes sending and clears the «нужен вход» stop, then drains whatever is pending.
    public func resume() {
        isPaused = false
        isAwaitingSignIn = false
        consecutiveFailures = 0
        if state == .paused || state == .awaitingSignIn {
            setState(.idle)
        }
        startDrainIfPossible()
    }

    /// Waits until the queue has nothing left to send, is paused or needs a sign-in.
    ///
    /// This is the deterministic hook for tests: with a manual clock the ten-second window and the
    /// retry pauses advance instantly. In the app the queue drains on its own after every enqueue,
    /// so nothing has to call this.
    public func flush() async {
        while !isPaused, !isAwaitingSignIn, !pending.isEmpty {
            startDrainIfPossible()
            guard let task = drainTask else {
                return
            }
            await task.value
        }
    }
}
