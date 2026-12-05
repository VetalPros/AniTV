import Foundation

extension ProgressSyncQueue {
    /// What one server answer means for the queue.
    enum SendOutcome {
        case accepted
        case unauthorised
        case rejected(Data)
        case throttled(retryAfter: TimeInterval?)
        case failed
        case cancelled
    }

    /// Whether the loop should continue or stop for now.
    enum DrainStep: Equatable {
        case proceed
        case stop
    }

    /// Outcome of reading the session token.
    enum TokenRead {
        case token(String)
        case signedOut
        case failed
    }

    /// Starts the drain task when there is work and nothing forbids it.
    func startDrainIfPossible() {
        guard drainTask == nil, !isPaused, !isAwaitingSignIn, !pending.isEmpty else {
            return
        }
        drainTask = Task { await self.drain() }
    }

    /// Sends batches until the queue is empty or stopped.
    func drain() async {
        defer {
            drainTask = nil
            if !isPaused, !isAwaitingSignIn, !pending.isEmpty {
                // A cancelled or interrupted drain must not strand records.
                startDrainIfPossible()
            } else if !isPaused, !isAwaitingSignIn {
                setState(.idle)
            }
        }

        while !pending.isEmpty, !isPaused, !isAwaitingSignIn {
            if Task.isCancelled {
                return
            }
            let now = clock.now()
            refill(at: now)

            switch await readToken() {
            case .signedOut:
                isAwaitingSignIn = true
                setState(.awaitingSignIn)
                return
            case .failed:
                consecutiveFailures += 1
                guard await waitFor(retryDelay(), from: clock.now()) else {
                    return
                }
                continue
            case let .token(token):
                if availableRecords < 1 {
                    guard await waitFor((1 - availableRecords) * Self.recordInterval, from: now) else {
                        return
                    }
                    continue
                }
                let eligible = eligibleEntries(at: now)
                if eligible.isEmpty {
                    guard let remaining = remainingWindow(at: now),
                          await waitFor(remaining, from: now)
                    else {
                        return
                    }
                    continue
                }
                // One request carries one kind: the service takes writes and deletions as
                // different bodies on different methods, so the oldest intent picks the batch.
                let kind = eligible[0].kind
                let sameKind = eligible.filter { $0.kind == kind }
                let size = min(sameKind.count, Self.maximumBatchSize, Int(availableRecords))
                let batch = Array(sameKind.prefix(size))
                availableRecords -= Double(batch.count)
                setState(.sending)
                let outcome = await send(batch, kind: kind, token: token)
                if await handle(outcome, batch: batch) == .stop {
                    return
                }
            }
        }
    }

    /// Sends one batch and maps the answer or the thrown error onto an outcome.
    ///
    /// - Parameters:
    ///   - batch: Records of the request; they stay in the pending map until the answer arrives.
    ///   - kind: What the request asks for; every record of the batch has this kind.
    ///   - token: Session token.
    /// - Returns: The meaning of the answer.
    func send(_ batch: [PendingEntry], kind: PendingKind, token: String) async -> SendOutcome {
        let server = server
        do {
            let mutation = try await withTimeout(seconds: requestTimeout) {
                switch kind {
                case .post:
                    try await server.updateWatchTimecodes(
                        batch.map {
                            WatchTimecodeUpdate(
                                episodeID: $0.episodeID,
                                time: $0.position,
                                isWatched: $0.isWatched
                            )
                        },
                        token: token
                    )
                case .delete:
                    try await server.deleteTimecodes(episodeIDs: batch.map(\.episodeID), token: token)
                }
            }
            switch mutation.status {
            case 200 ..< 300:
                return .accepted
            case 401, 403:
                return .unauthorised
            case 422:
                return .rejected(mutation.payload)
            case 429:
                return .throttled(retryAfter: mutation.retryAfter)
            default:
                return .failed
            }
        } catch {
            return Task.isCancelled ? .cancelled : .failed
        }
    }

    /// Applies one outcome: completes or keeps records, waits when the queue must pause.
    ///
    /// A record stays in the pending map (and in the persistence domain) until the service answers
    /// `2xx` or `422`. A crash while the request is in flight therefore re-sends the record after a
    /// relaunch instead of losing it; `200` is still not treated as proof of anything.
    ///
    /// - Parameters:
    ///   - outcome: Meaning of the last answer.
    ///   - batch: Records that were in flight.
    /// - Returns: Whether the loop continues or stops.
    func handle(_ outcome: SendOutcome, batch: [PendingEntry]) async -> DrainStep {
        switch outcome {
        case .accepted:
            consecutiveFailures = 0
            markAttempt(batch)
            complete(batch)
            return .proceed
        case .unauthorised:
            refund(batch.count)
            isAwaitingSignIn = true
            setState(.awaitingSignIn)
            return .stop
        case let .rejected(payload):
            let dropped = droppedIndexes(batch: batch, payload: payload)
            let rejected = batch.enumerated().compactMap { dropped.contains($0.offset) ? $0.element : nil }
            complete(rejected)
            return .proceed
        case let .throttled(retryAfter):
            guard await waitFor(max(1, retryAfter ?? Self.defaultRetryAfter), from: clock.now()) else {
                return .stop
            }
            return .proceed
        case .failed:
            refund(batch.count)
            consecutiveFailures += 1
            guard await waitFor(retryDelay(), from: clock.now()) else {
                return .stop
            }
            return .proceed
        case .cancelled:
            refund(batch.count)
            return .stop
        }
    }

    /// Reads the session token, distinguishing "signed out" from a store that cannot answer.
    ///
    /// - Returns: The token, a signed-out marker or a retryable failure.
    func readToken() async -> TokenRead {
        do {
            guard let token = try await tokens.load() else {
                return .signedOut
            }
            return .token(token)
        } catch {
            return .failed
        }
    }

    /// Suspends the drain for `duration`, publishing the waiting state.
    ///
    /// - Parameters:
    ///   - duration: Seconds to wait.
    ///   - now: Instant the wait starts at.
    /// - Returns: `false` when the task was cancelled and the drain must stop.
    func waitFor(_ duration: TimeInterval, from now: Date) async -> Bool {
        let safe = max(0, duration)
        guard safe > 0 else {
            return true
        }
        setState(.backoff(until: now.addingTimeInterval(safe)))
        do {
            try await clock.sleep(for: safe)
            return true
        } catch {
            return false
        }
    }

    /// Exponential pause for the current number of consecutive failures.
    ///
    /// - Returns: Seconds: 2, 4, 8, 16, 32, then 60 forever.
    func retryDelay() -> TimeInterval {
        let exponent = min(max(consecutiveFailures - 1, 0), 5)
        return min(Self.retryBackoffBase * pow(2, Double(exponent)), Self.retryBackoffCap)
    }

    /// Adds the elapsed time back into the token bucket, never above one full batch.
    ///
    /// - Parameter now: Current instant.
    func refill(at now: Date) {
        let elapsed = now.timeIntervalSince(lastRefillAt)
        guard elapsed > 0 else {
            return
        }
        availableRecords = min(
            Double(Self.maximumBatchSize),
            availableRecords + elapsed / Self.recordInterval
        )
        lastRefillAt = now
    }

    /// Returns records the service refused without writing them back to the bucket.
    ///
    /// - Parameter count: Number of records that came back.
    func refund(_ count: Int) {
        availableRecords = min(Double(Self.maximumBatchSize), availableRecords + Double(count))
    }
}
