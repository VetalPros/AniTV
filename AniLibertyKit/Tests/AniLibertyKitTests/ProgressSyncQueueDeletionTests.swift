@testable import AniLibertyKit
import Foundation
import Testing

/// The deletion side of ``ProgressSyncQueue``: taking a watched mark off is a `DELETE` on the
/// timecode resource, not a write of a zero position, so it gets its own suite.
@Suite("Progress sync queue deletions")
struct ProgressSyncQueueDeletionTests {
    private static let token = "session-token-never-logged"

    @Test("A deletion survives a restart and goes out as one DELETE, never as a write")
    func deletionSurvivesRestart() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let episode = UUID()
        let firstServer = ProgressServerDouble()
        let first = Self.queue(server: firstServer, clock: clock, defaults: throwaway.defaults)

        await first.pause()
        await first.enqueueDeletion(of: episode)
        #expect(throwaway.defaults.data(forKey: ProgressSyncQueue.pendingStorageKey) != nil)
        #expect(await firstServer.deleteBatches.isEmpty)

        let secondServer = ProgressServerDouble()
        let second = Self.queue(server: secondServer, clock: clock, defaults: throwaway.defaults)
        await second.flush()

        // One request, one identifier, and the write endpoint was not touched.
        #expect(await secondServer.deleteBatches == [[episode]])
        #expect(await secondServer.batches.isEmpty)
        #expect(await second.pendingCount == 0)
        #expect(throwaway.defaults.data(forKey: ProgressSyncQueue.pendingStorageKey) == nil)
    }

    @Test("A write and a deletion of one episode leave exactly one pending entry")
    func writeAndDeletionReplaceEachOther() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let episode = UUID()
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        // The viewer pauses, then takes the mark off: the pending write is not sent at all.
        await queue.pause()
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 640))
        await queue.enqueueDeletion(of: episode)
        #expect(await queue.pendingCount == 1)
        await queue.resume()
        await queue.flush()

        #expect(await server.batches.isEmpty)
        #expect(await server.deleteBatches == [[episode]])
        #expect(await queue.pendingCount == 0)

        // And the other way round: marking an episode cancels its unsent deletion.
        await queue.pause()
        await queue.enqueueDeletion(of: episode)
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 200, isWatched: true))
        #expect(await queue.pendingCount == 1)
        await queue.resume()
        await queue.flush()

        #expect(await server.deleteBatches == [[episode]])
        #expect(await server.batches.count == 1)
        #expect(await server.batches.first?.first?.time == 200)
        #expect(await server.batches.first?.first?.isWatched == true)
        #expect(await queue.pendingCount == 0)
    }

    @Test("A batch carries one kind at a time")
    func batchCarriesOneKind() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let written = UUID()
        let deleted = UUID()
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.pause()
        await queue.enqueue(ProgressSyncUpdate(episodeID: written, position: 60))
        await queue.enqueueDeletion(of: deleted)
        await queue.resume()
        await queue.flush()

        #expect(await server.batches.map { $0.map(\.releaseEpisodeID) } == [[written.uuidString.lowercased()]])
        #expect(await server.deleteBatches == [[deleted]])
        #expect(await queue.pendingCount == 0)
    }

    @Test("A 422 drops the refused deletion and sends the rest")
    func rejectedDeletionIsDropped() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let bad = UUID()
        let good = UUID()
        let rejection = Data(#"{"errors":{"0.release_episode_id":["Количество символов … 36."]}}"#.utf8)
        let server = ProgressServerDouble(outcomes: [
            .answered(status: 422, payload: rejection, retryAfter: nil),
            .accepted,
        ])
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.pause()
        await queue.enqueueDeletion(of: bad)
        clock.advance(by: 1)
        await queue.enqueueDeletion(of: good)
        await queue.resume()
        await queue.flush()

        let batches = await server.deleteBatches
        #expect(batches.count == 2)
        #expect(batches.first?.count == 2)
        #expect(batches.last == [good])
        #expect(await queue.pendingCount == 0)
    }

    @Test("A 403 on a deletion stops the queue, keeps it and asks for a sign-in")
    func forbiddenDeletionStops() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let episode = UUID()
        let server = ProgressServerDouble(outcomes: [
            .answered(status: 403, payload: Data(#"{"message":"This action is unauthorized."}"#.utf8),
                      retryAfter: nil),
            .accepted,
        ])
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.enqueueDeletion(of: episode)
        await queue.flush()

        #expect(await queue.currentState == .awaitingSignIn)
        #expect(await queue.pendingCount == 1)
        #expect(await server.deleteBatches == [[episode]])

        await queue.resume()
        await queue.flush()
        #expect(await server.deleteBatches.count == 2)
        #expect(await queue.pendingCount == 0)
        #expect(await queue.currentState == .idle)
    }

    @Test("A pending record written before deletions existed reads as a write")
    func legacyPendingReadsAsWrite() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let episode = UUID()

        // Exactly what the queue wrote before `kind` existed: no such key at all.
        let legacy: [[String: Any]] = [
            [
                "episodeID": episode.uuidString,
                "position": 120,
                "isWatched": false,
                "updatedAt": clock.current.timeIntervalSinceReferenceDate,
            ],
        ]
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        throwaway.defaults.set(legacyData, forKey: ProgressSyncQueue.pendingStorageKey)

        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)
        await queue.flush()

        #expect(await server.batches.count == 1)
        #expect(await server.batches.first?.first?.releaseEpisodeID == episode.uuidString.lowercased())
        #expect(await server.batches.first?.first?.time == 120)
        #expect(await server.deleteBatches.isEmpty)
        #expect(await queue.pendingCount == 0)
    }

    private static func queue(
        server: ProgressServerDouble,
        clock: ManualClock,
        defaults: UserDefaults
    ) -> ProgressSyncQueue {
        ProgressSyncQueue(
            server: server,
            tokens: InMemoryTokenStore(token: token),
            storage: ProgressSyncStorage(defaults: defaults),
            clock: clock
        )
    }
}
