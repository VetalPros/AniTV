@testable import AniLibertyKit
import Foundation
import Testing

@Suite("Progress sync queue")
struct ProgressSyncQueueTests {
    private static let token = "session-token-never-logged"

    // MARK: - Batching

    @Test("The newest value of an episode replaces the older one")
    func latestValueWins() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)
        let episode = UUID()

        await queue.pause()
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 10))
        clock.advance(by: 1)
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 20))
        await queue.resume()
        await queue.flush()

        let batches = await server.batches
        #expect(batches.count == 1)
        #expect(batches.first?.count == 1)
        #expect(batches.first?.first?.time == 20)
        #expect(await queue.pendingCount == 0)
        // A `200` is not a confirmation: the queue never reads the server back.
        #expect(await server.historyRequests.isEmpty)
    }

    @Test("A value inside the ten-second window waits and the watched flag still travels")
    func windowDefers() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let start = clock.current
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)
        let episode = UUID()

        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 10))
        await queue.flush()
        clock.advance(by: 5)
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 20, isWatched: true))
        await queue.flush()

        let batches = await server.batches
        #expect(batches.count == 2)
        #expect(batches.last?.first?.time == 20)
        #expect(batches.last?.first?.isWatched == true)
        // The second write waited out the five remaining seconds of the window.
        #expect(clock.current.timeIntervalSince(start) >= ProgressSyncQueue.perEpisodeWindow)
        #expect(await queue.pendingCount == 0)
    }

    @Test("A batch is capped at fifty records, one at a time, and the limiter paces the rest")
    func batchCapAndSingleFlight() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let start = clock.current
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)
        let updates = (0 ..< 55).map { index in
            ProgressSyncUpdate(episodeID: UUID(), position: Double(index))
        }

        await queue.pause()
        await queue.enqueue(contentsOf: updates)
        await queue.resume()
        await queue.flush()

        let batches = await server.batches
        // The first burst carries a full batch; the remaining five are earned by the limiter.
        #expect(batches.first?.count == ProgressSyncQueue.maximumBatchSize)
        #expect(batches.joined().count == 55)
        #expect(batches.allSatisfy { $0.count <= ProgressSyncQueue.maximumBatchSize })
        // The double never saw two requests at once.
        #expect(await server.peakInFlight == 1)
        // Every record after the burst cost 1.5 s of refill, never less.
        #expect(clock.current.timeIntervalSince(start) >= 5 * ProgressSyncQueue.recordInterval)
    }

    // MARK: - Refusals

    @Test("A 403 stops the queue, keeps the record and asks for a sign-in")
    func forbiddenStopsAndKeeps() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let server = ProgressServerDouble(outcomes: [
            .answered(status: 403, payload: Data(#"{"message":"This action is unauthorized."}"#.utf8),
                      retryAfter: nil),
            .accepted,
        ])
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)
        let episode = UUID()

        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 120))
        await queue.flush()

        #expect(await queue.currentState == .awaitingSignIn)
        #expect(await queue.pendingCount == 1)
        #expect(await server.batches.count == 1)

        // Records enqueued while stopped do not go out either.
        await queue.enqueue(ProgressSyncUpdate(episodeID: episode, position: 300))
        await queue.flush()
        #expect(await server.batches.count == 1)
        #expect(await queue.pendingCount == 1)

        // After a successful sign-in the newest value is delivered and nothing is lost.
        await queue.resume()
        await queue.flush()
        #expect(await server.batches.count == 2)
        #expect(await server.batches.last?.first?.time == 300)
        #expect(await queue.pendingCount == 0)
        #expect(await queue.currentState == .idle)
    }

    @Test("A 422 drops the named element and sends the rest")
    func rejectedElementIsDropped() async throws {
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
        await queue.enqueue(ProgressSyncUpdate(episodeID: bad, position: 10))
        clock.advance(by: 1)
        await queue.enqueue(ProgressSyncUpdate(episodeID: good, position: 20))
        await queue.resume()
        await queue.flush()

        let batches = await server.batches
        #expect(batches.count == 2)
        #expect(batches[0].count == 2)
        #expect(batches[1].count == 1)
        #expect(batches[1].first?.releaseEpisodeID == good.uuidString.lowercased())
        #expect(await queue.pendingCount == 0)
    }

    @Test("A 429 pauses for the delay the service asked for")
    func throttledPauses() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let start = clock.current
        let server = ProgressServerDouble(outcomes: [
            .answered(status: 429, payload: Data(), retryAfter: 30),
            .accepted,
        ])
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 42))
        await queue.flush()

        #expect(await server.batches.count == 2)
        #expect(clock.current.timeIntervalSince(start) >= 30)
        #expect(await queue.pendingCount == 0)
    }

    @Test("A transport failure retries with an exponential pause")
    func networkFailureRetries() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let start = clock.current
        let server = ProgressServerDouble(outcomes: [
            .failed(.transport("offline")),
            .accepted,
        ])
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 42))
        await queue.flush()

        #expect(await server.batches.count == 2)
        #expect(clock.current.timeIntervalSince(start) >= ProgressSyncQueue.retryBackoffBase)
        #expect(await queue.pendingCount == 0)
    }

    @Test("A request that never answers is abandoned by the watchdog and retried")
    func requestTimeout() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let server = ProgressServerDouble(outcomes: [.hang, .accepted])
        let queue = ProgressSyncQueue(
            server: server,
            tokens: InMemoryTokenStore(token: Self.token),
            storage: ProgressSyncStorage(defaults: throwaway.defaults),
            clock: clock,
            requestTimeout: 0.05
        )
        let started = Date()

        await queue.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 42))
        await queue.flush()

        #expect(await server.batches.count == 2)
        #expect(Date().timeIntervalSince(started) >= 0.05)
        #expect(await queue.pendingCount == 0)
    }

    // MARK: - Persistence and control

    @Test("An unsent record survives a restart")
    func survivesRestart() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let firstServer = ProgressServerDouble()
        let first = Self.queue(server: firstServer, clock: clock, defaults: throwaway.defaults)

        await first.pause()
        await first.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 240))
        #expect(throwaway.defaults.data(forKey: ProgressSyncQueue.pendingStorageKey) != nil)
        #expect(await firstServer.batches.isEmpty)

        let secondServer = ProgressServerDouble()
        let second = Self.queue(server: secondServer, clock: clock, defaults: throwaway.defaults)
        await second.flush()

        #expect(await secondServer.batches.count == 1)
        #expect(await secondServer.batches.first?.first?.time == 240)
        #expect(await second.pendingCount == 0)
        #expect(throwaway.defaults.data(forKey: ProgressSyncQueue.pendingStorageKey) == nil)
    }

    @Test("A record stays stored while its request is in flight, so a crash re-sends it")
    func survivesCrashDuringRequest() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let hanging = ProgressServerDouble(outcomes: [.hang])
        let first = ProgressSyncQueue(
            server: hanging,
            tokens: InMemoryTokenStore(token: Self.token),
            storage: ProgressSyncStorage(defaults: throwaway.defaults),
            clock: clock,
            requestTimeout: 5
        )

        await first.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 90))
        for _ in 0 ..< 1000 {
            if await hanging.batches.count == 1 {
                break
            }
            await Task.yield()
        }
        #expect(await hanging.batches.count == 1)
        #expect(throwaway.defaults.data(forKey: ProgressSyncQueue.pendingStorageKey) != nil)

        // The "relaunch" happens while the first request still hangs.
        let secondServer = ProgressServerDouble()
        let second = Self.queue(server: secondServer, clock: clock, defaults: throwaway.defaults)
        await second.flush()
        #expect(await secondServer.batches.count == 1)
        #expect(await second.pendingCount == 0)

        await first.pause()
    }

    @Test("Pause keeps the queue silent until resume")
    func pauseAndResume() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let server = ProgressServerDouble()
        let queue = Self.queue(server: server, clock: clock, defaults: throwaway.defaults)

        await queue.pause()
        await queue.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 60))
        await queue.flush()

        #expect(await server.batches.isEmpty)
        #expect(await queue.pendingCount == 1)
        #expect(await queue.currentState == .paused)
        #expect(await queue.isSuspended)

        await queue.resume()
        await queue.flush()
        #expect(await server.batches.count == 1)
        #expect(await queue.pendingCount == 0)
    }

    @Test("Without a session token the queue waits instead of sending")
    func missingToken() async throws {
        let throwaway = try ThrowawayDefaults()
        defer { throwaway.cleanUp() }
        let clock = ManualClock()
        let server = ProgressServerDouble()
        let queue = ProgressSyncQueue(
            server: server,
            tokens: InMemoryTokenStore(token: nil),
            storage: ProgressSyncStorage(defaults: throwaway.defaults),
            clock: clock
        )

        await queue.enqueue(ProgressSyncUpdate(episodeID: UUID(), position: 60))
        await queue.flush()

        #expect(await server.batches.isEmpty)
        #expect(await queue.pendingCount == 1)
        #expect(await queue.currentState == .awaitingSignIn)
    }

    // MARK: - Request shape

    @Test("A 429 answer carries the Retry-After header as a delay")
    func retryAfterHeader() async throws {
        let transport = StubTransport { request in
            guard let url = request.url,
                  let response = HTTPURLResponse(
                      url: url,
                      statusCode: 429,
                      httpVersion: "HTTP/1.1",
                      headerFields: ["Retry-After": "42"]
                  )
            else {
                throw StubTransport.StubError.missingURL
            }
            return (Data(), response)
        }
        let client = AniLibertyClient(transport: transport, accountTransport: transport)

        let mutation = try await client.updateWatchTimecodes(
            [WatchTimecodeUpdate(releaseEpisodeID: UUID().uuidString.lowercased(), time: 1, isWatched: false)],
            token: Self.token
        )

        #expect(mutation.status == 429)
        #expect(mutation.retryAfter == 42)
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
