import AniLibertyKit
import Foundation
import Observation
import os

/// The app's one progress-sync face: the switch, the queue and the history read, in a single place.
///
/// Everything network-related lives in the Kit's ``ProgressSyncQueue`` (a 10 s window per episode, batches,
/// a rate limit, retries, persistence across a relaunch) and ``ProgressHistorySync`` (a merge with a 30 s
/// tolerance). This type only decides *when* they run and owns the preference the settings screen shows:
///
/// * ``enqueue(_:isWatched:)`` is what the player calls after it wrote a record locally; it never waits for
///   the network, because leaving the player must not wait for it either.
/// * ``syncOnActivation()`` reads the account's history and merges it into the local store. It runs once per
///   activation, only with the switch on and a session present; a missing session is not an error the viewer
///   sees.
/// * ``setEnabled(_:)`` pauses or resumes the queue. A paused queue keeps every pending record, so turning
///   the switch back on delivers them; while it is off nothing new is queued either.
/// * ``accountMayHaveChanged(isSignedIn:)`` is the sign-in path: a successful pairing resumes a queue that
///   stopped on `403` and merges the account's history.
///
/// One instance serves the whole process (``shared``), so the settings screen, the shell and the player all
/// look at the same queue and the same state. A UI-test process gets offline doubles instead of the live
/// account — see ``ProgressSyncEnvironment``.
@MainActor
@Observable
final class ProgressSyncService {
    /// The instance the app uses.
    static let shared = ProgressSyncService(
        settingsStore: ProgressSyncSettingsStore(defaults: ProgressSyncEnvironment.settingsDefaults),
        tokens: ProgressSyncEnvironment.tokens,
        server: ProgressSyncEnvironment.server,
        storage: ProgressSyncEnvironment.storage,
        readsHistory: ProgressSyncEnvironment.readsHistory
    )

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "ProgressSync")

    /// Whether progress is sent to the account and the account's history is merged back.
    private(set) var isEnabled: Bool

    /// What the queue is doing right now, for the line under the switch.
    private(set) var state: ProgressSyncState = .idle

    /// The account's write queue; one for the whole app.
    @ObservationIgnored private let queue: ProgressSyncQueue

    @ObservationIgnored private let settingsStore: ProgressSyncSettingsStoring
    @ObservationIgnored private let tokens: any AuthTokenStoring
    @ObservationIgnored private let progressStore: any PlaybackProgressStoring
    /// `nil` in a UI-test process, where nothing may read the account.
    @ObservationIgnored private let historySync: ProgressHistorySync?
    @ObservationIgnored private let relay: ProgressSyncStateRelay
    /// Guards against two activations starting a read at the same time.
    @ObservationIgnored private var isSyncingHistory = false

    /// Creates a service.
    ///
    /// The app builds exactly one with ``shared``; the arguments exist so the wiring stays explicit and the
    /// UI-test doubles can be swapped in without a second code path inside the type.
    ///
    /// - Parameters:
    ///   - settingsStore: Where the switch is persisted.
    ///   - tokens: Session store.
    ///   - server: The progress calls.
    ///   - storage: Persistence of unsent records.
    ///   - readsHistory: Whether the history may be read in this process.
    ///   - progressStore: Local store the history merge writes into.
    ///   - requestTimeout: Watchdog for one write request, in seconds.
    init(
        settingsStore: ProgressSyncSettingsStoring,
        tokens: any AuthTokenStoring,
        server: any ProgressSyncServer,
        storage: ProgressSyncStorage,
        readsHistory: Bool,
        progressStore: any PlaybackProgressStoring = PlaybackProgressStore(),
        requestTimeout: TimeInterval = ProgressSyncQueue.defaultRequestTimeout
    ) {
        let relay = ProgressSyncStateRelay()
        self.relay = relay
        self.settingsStore = settingsStore
        self.tokens = tokens
        self.progressStore = progressStore
        isEnabled = settingsStore.load()
        if ProcessInfo.processInfo.arguments.contains(ProgressSyncEnvironment.disabledArgument) {
            isEnabled = false
        }
        queue = ProgressSyncQueue(
            server: server,
            tokens: tokens,
            storage: storage,
            requestTimeout: requestTimeout,
            stateDidChange: { state in relay.publish(state) }
        )
        historySync = readsHistory
            ? ProgressHistorySync(server: server, tokens: tokens, progress: progressStore)
            : nil
        relay.observe { [weak self] state in
            Task { @MainActor in self?.state = state }
        }
        // A queue that starts with the switch off stays stopped; one that starts on delivers whatever the
        // previous launch left unsent, because the queue persisted those records for exactly this moment.
        Task {
            if isEnabled {
                await queue.resume()
            } else {
                await queue.pause()
            }
        }
        let mode = "ui-testing \(ProgressSyncEnvironment.isUITesting),"
            + " history \(historySync != nil ? "on" : "off")"
        Self.logger.info(
            "Progress sync starts \(self.isEnabled ? "on" : "off", privacy: .public) (\(mode, privacy: .public))"
        )
    }

    // MARK: - The switch

    /// Turns syncing on or off, persists it and starts or stops the queue.
    ///
    /// Turning it off never drops anything: ``ProgressSyncQueue/pause()`` keeps every pending record, and a
    /// later ``ProgressSyncQueue/resume()`` delivers them.
    ///
    /// - Parameter isEnabled: What the viewer chose.
    func setEnabled(_ isEnabled: Bool) {
        guard isEnabled != self.isEnabled else {
            return
        }
        self.isEnabled = isEnabled
        settingsStore.save(isEnabled)
        Self.logger.info("Progress sync switched \(isEnabled ? "on" : "off", privacy: .public)")
        Task {
            if isEnabled {
                await queue.resume()
            } else {
                await queue.pause()
            }
        }
    }

    // MARK: - The player's feed

    /// Queues one locally saved record without waiting for the network.
    ///
    /// Called from the player's progress write on a background `Task`: the picture and the exit path never
    /// wait for a request, and the queue itself owns the ten-second window and the rate limit.
    ///
    /// - Parameters:
    ///   - progress: Record the player just wrote into the local store.
    ///   - isWatched: Whether this write is the end of the episode.
    func enqueue(_ progress: PlaybackProgress, isWatched: Bool) {
        guard isEnabled else {
            return
        }
        let update = ProgressSyncUpdate(
            episodeID: progress.episodeID,
            position: progress.position,
            isWatched: isWatched
        )
        Task { await queue.enqueue(update) }
    }

    /// Queues the removal of an episode's account record without waiting for the network.
    ///
    /// Dropping a watched mark is a deletion: a zero-position write would leave the `is_watched` flag behind,
    /// and the service keeps that flag in the record it deletes. The switch is honoured here for the same
    /// reason as in ``enqueue(_:isWatched:)`` — while syncing is off nothing new is queued and the account stays
    /// as it was.
    ///
    /// - Parameter episodeID: Episode whose account record should disappear.
    func enqueueDeletion(of episodeID: UUID) {
        guard isEnabled else {
            return
        }
        Task { await queue.enqueueDeletion(of: episodeID) }
    }

    // MARK: - Reading

    /// Merges the account's history into the local store, once per activation of the app.
    ///
    /// Nothing here is scheduled: the shell calls it when it appears and when the app becomes active again.
    /// A missing session is silent — a television that was never paired keeps its local history and shows no
    /// error. When something was applied, «Медиатека» is told to re-read the store through the project's
    /// existing signal.
    func syncOnActivation() async {
        guard isEnabled, let historySync, !isSyncingHistory else {
            return
        }
        // Set before the first suspension point: two activations can arrive while the token is being read, and
        // the second must not start a second pair of requests.
        isSyncingHistory = true
        defer { isSyncingHistory = false }
        guard let token = try? await tokens.load(), !token.isEmpty else {
            Self.logger.info("History not merged: no session")
            return
        }
        do {
            let result = try await historySync.syncFromHistory()
            Self.logger.info(
                "History merged: applied \(result.applied), unchanged \(result.unchanged), skipped \(result.skipped)"
            )
            if result.applied > 0 {
                NotificationCenter.default.post(name: .anitvPlaybackProgressChanged, object: nil)
            }
        } catch ProgressSyncError.notSignedIn {
            // Expected on a TV without a session: the local history stays as it is and nothing is shown.
            Self.logger.info("History not merged: no session")
        } catch {
            Self.logger.error("History merge failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Reacts to the profile cover closing, where signing in or out happens.
    ///
    /// A session resumes a queue that stopped on `403` and merges the account's history; signing out leaves
    /// the pending records alone, because they belong to this device and are delivered after the next sign-in.
    ///
    /// - Parameter isSignedIn: Whether the account is paired after the change.
    func accountMayHaveChanged(isSignedIn: Bool) async {
        guard isEnabled, isSignedIn else {
            return
        }
        await queue.resume()
        await syncOnActivation()
    }
}

/// Carries the queue's state across the actor boundary without the queue knowing about SwiftUI.
///
/// The queue takes its observer in the initialiser, before the service can legally capture `self`; this small
/// box is installed first, handed to the queue, and pointed at the service once construction is finished.
private final class ProgressSyncStateRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var observer: (@Sendable (ProgressSyncState) -> Void)?

    /// Installs the receiver of every later state.
    ///
    /// - Parameter observer: Called on the queue's executor; the service hops to the main actor itself.
    func observe(_ observer: @escaping @Sendable (ProgressSyncState) -> Void) {
        lock.lock()
        self.observer = observer
        lock.unlock()
    }

    /// Sends one state to the receiver, if there is one yet.
    ///
    /// - Parameter state: What the queue is doing now.
    func publish(_ state: ProgressSyncState) {
        lock.lock()
        let observer = observer
        lock.unlock()
        observer?(state)
    }
}
