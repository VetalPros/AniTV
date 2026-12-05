import Foundation

extension ProgressSyncQueue {
    /// What the service has to do with an episode.
    enum PendingKind: String, Codable, Sendable {
        /// Write a position: `POST /accounts/users/me/views/timecodes`.
        case post
        /// Forget the record, including its watched mark: `DELETE` on the same path.
        case delete
    }

    /// One unsent record; the persisted shape.
    ///
    /// `kind` was added when the queue learned to unmark an episode. Records persisted before that
    /// have no such key and are read as ``PendingKind/post``; an unknown value is read the same way
    /// instead of failing the whole slot.
    struct PendingEntry: Codable, Equatable {
        let episodeID: UUID
        let position: Double
        let isWatched: Bool
        let updatedAt: Date
        let kind: PendingKind

        /// Creates an entry.
        ///
        /// - Parameters:
        ///   - episodeID: Episode the intent belongs to.
        ///   - position: Position in seconds; meaningful for a write only.
        ///   - isWatched: Whether the episode is finished; meaningful for a write only.
        ///   - updatedAt: Moment the intent was recorded.
        ///   - kind: Whether this is a write or a deletion; a write by default.
        init(
            episodeID: UUID,
            position: Double,
            isWatched: Bool,
            updatedAt: Date,
            kind: PendingKind = .post
        ) {
            self.episodeID = episodeID
            self.position = position
            self.isWatched = isWatched
            self.updatedAt = updatedAt
            self.kind = kind
        }

        /// Decodes stored work, accepting payloads written before ``kind`` existed.
        ///
        /// - Parameter decoder: Decoder positioned on the stored object.
        /// - Throws: `DecodingError` when a required field is missing.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: PendingEntryKey.self)
            episodeID = try container.decode(UUID.self, forKey: .episodeID)
            position = try container.decode(Double.self, forKey: .position)
            isWatched = try container.decode(Bool.self, forKey: .isWatched)
            updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            let rawKind = try container.decodeIfPresent(String.self, forKey: .kind)
            kind = rawKind.flatMap(PendingKind.init(rawValue:)) ?? .post
        }

        /// Encodes the entry in the current shape, `kind` included.
        ///
        /// - Parameter encoder: Encoder of the persistence domain.
        /// - Throws: `EncodingError` when a value cannot be encoded.
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: PendingEntryKey.self)
            try container.encode(episodeID, forKey: .episodeID)
            try container.encode(position, forKey: .position)
            try container.encode(isWatched, forKey: .isWatched)
            try container.encode(updatedAt, forKey: .updatedAt)
            try container.encode(kind, forKey: .kind)
        }
    }

    /// Puts records into the pending map, newest value winning per episode.
    ///
    /// A write and a deletion share one slot per episode: whichever comes last wins, so a pending
    /// write never travels next to the deletion of the same episode.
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

    /// Puts a deletion into the pending map, replacing any value of the same episode.
    ///
    /// - Parameters:
    ///   - episodeIDs: Episodes whose record should disappear.
    ///   - now: Timestamp given to every record of the call.
    func storeDeletions(_ episodeIDs: [UUID], at now: Date) {
        for episodeID in episodeIDs {
            pending[episodeID] = PendingEntry(
                episodeID: episodeID,
                position: 0,
                isWatched: false,
                updatedAt: now,
                kind: .delete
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

/// Keys of the persisted pending record.
///
/// At file scope rather than inside ``ProgressSyncQueue/PendingEntry``: the entry already lives
/// one level deep, and the linter's nesting budget is one.
private enum PendingEntryKey: String, CodingKey {
    case episodeID
    case position
    case isWatched
    case updatedAt
    case kind
}
