import Foundation

extension ProgressSyncQueue {
    /// One unsent record; the persisted shape.
    struct PendingEntry: Codable, Equatable {
        let episodeID: UUID
        let position: Double
        let isWatched: Bool
        let updatedAt: Date
    }

    /// Puts records into the pending map, newest value winning per episode.
    ///
    /// - Parameters:
    ///   - updates: Records to store; a non-finite position is skipped.
    ///   - now: Timestamp given to every record of the call.
    func store(_ updates: [ProgressSyncUpdate], at now: Date) {
        for update in updates where update.position.isFinite {
            pending[update.episodeID] = PendingEntry(
                episodeID: update.episodeID,
                position: update.position,
                isWatched: update.isWatched,
                updatedAt: now
            )
        }
    }

    /// Records the moment a batch was delivered, starting each episode's ten-second window.
    ///
    /// - Parameter batch: Records the service accepted.
    func markAttempt(_ batch: [PendingEntry]) {
        let at = clock.now()
        for entry in batch {
            lastAttemptAt[entry.episodeID] = at
        }
    }

    /// Records whose ten-second window has passed, oldest first.
    ///
    /// - Parameter now: Current instant.
    /// - Returns: Records ready to be sent.
    func eligibleEntries(at now: Date) -> [PendingEntry] {
        pending.values.filter { entry in
            guard let last = lastAttemptAt[entry.episodeID] else {
                return true
            }
            return now.timeIntervalSince(last) >= Self.perEpisodeWindow
        }.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt < rhs.updatedAt
            }
            return lhs.episodeID.uuidString < rhs.episodeID.uuidString
        }
    }

    /// Seconds until the next pending record leaves its window, when none is ready now.
    ///
    /// - Parameter now: Current instant.
    /// - Returns: The shortest remaining window, or `nil` when nothing waits.
    func remainingWindow(at now: Date) -> TimeInterval? {
        let waits = pending.values.compactMap { entry -> TimeInterval? in
            guard let last = lastAttemptAt[entry.episodeID] else {
                return nil
            }
            return max(0, Self.perEpisodeWindow - now.timeIntervalSince(last))
        }
        return waits.min()
    }

    /// Removes exactly the values that were answered for, so a newer enqueue survives the request.
    ///
    /// - Parameter batch: Records the service accepted or permanently rejected.
    func complete(_ batch: [PendingEntry]) {
        for entry in batch where pending[entry.episodeID] == entry {
            pending.removeValue(forKey: entry.episodeID)
        }
        persist()
    }

    /// Element indexes a `422` answer names as invalid.
    ///
    /// The service answers `{"errors":{"0.release_episode_id":["…"]}}`, so the key before the first
    /// dot is the element index. An answer that names no usable index costs the first element, which
    /// guarantees the batch cannot loop forever.
    ///
    /// - Parameters:
    ///   - batch: Records that were rejected.
    ///   - payload: Raw `422` body.
    /// - Returns: Indexes to drop.
    func droppedIndexes(batch: [PendingEntry], payload: Data) -> Set<Int> {
        guard batch.count > 1,
              let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let errors = object["errors"] as? [String: Any]
        else {
            return [0]
        }
        var indexes: Set<Int> = []
        for key in errors.keys {
            let head = key.split(separator: ".").first.map(String.init) ?? key
            if let index = Int(head), batch.indices.contains(index) {
                indexes.insert(index)
            }
        }
        return indexes.isEmpty ? [0] : indexes
    }

    /// Publishes a state change to the optional observer.
    ///
    /// - Parameter newState: State the queue just entered.
    func setState(_ newState: ProgressSyncState) {
        guard state != newState else {
            return
        }
        state = newState
        stateDidChange?(newState)
    }

    /// Reads the unsent records from the injected domain, newest value per episode.
    ///
    /// - Parameter defaults: Persistence domain.
    /// - Returns: The pending map, empty when nothing usable is stored.
    static func storedEntries(in defaults: UserDefaults) -> [UUID: PendingEntry] {
        guard let data = defaults.data(forKey: pendingStorageKey),
              let records = try? JSONDecoder().decode([PendingEntry].self, from: data)
        else {
            return [:]
        }
        var map: [UUID: PendingEntry] = [:]
        for record in records {
            if let current = map[record.episodeID], current.updatedAt > record.updatedAt {
                continue
            }
            map[record.episodeID] = record
        }
        return map
    }

    /// Writes the pending map back to the injected domain, or clears an empty slot.
    func persist() {
        guard !pending.isEmpty else {
            storage.defaults.removeObject(forKey: Self.pendingStorageKey)
            return
        }
        let records = pending.values.sorted { $0.updatedAt < $1.updatedAt }
        guard let data = try? JSONEncoder().encode(records) else {
            return
        }
        storage.defaults.set(data, forKey: Self.pendingStorageKey)
    }
}
