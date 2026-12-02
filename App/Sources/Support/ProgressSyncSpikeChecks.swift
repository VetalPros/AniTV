import AniLibertyKit
import Foundation

/// The six questions of the spike, one function per question.
///
/// They run in order against one episode that had no progress when the run started, and every function
/// records its request, status and answer in the report. Nothing here is production code: the player still
/// writes progress locally.
extension ProgressSyncSpike {
    /// One history read the checks ask for: the label it is logged under, the filter, and the episode.
    struct HistoryRead {
        let label: String
        let status: WatchHistoryStatus
        let episodeID: String
    }

    // MARK: - Q1

    /// Sends one plain progress record and records what the service answers.
    ///
    /// - Returns: `true` when the write was accepted, so the cleanup knows the record exists.
    static func writeFirst(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async -> Set<String> {
        let update = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 123, isWatched: false)
        let body = (try? JSONEncoder().encode([update])).map { String(bytes: $0, encoding: .utf8) ?? "" } ?? "<?>"
        await report.line("Q1 request | POST /accounts/users/me/views/timecodes | body \(body)")
        do {
            let result = try await client.updateWatchTimecodes([update], token: token)
            await log(report, "Q1 answer", "POST /views/timecodes", status: result.status, payload: result.payload)
            return result.isAccepted ? [episodeID] : []
        } catch {
            await logFailure(report, "Q1 answer", "POST /views/timecodes", error)
            return []
        }
    }

    // MARK: - Q2

    /// Looks for the new record in the history, with and without the status filter.
    static func checkHistory(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async {
        do {
            let unwatched = try await client.watchHistory(token: token, status: .unwatched, limit: 20)
            await log(
                report,
                "Q2 list",
                "GET /views/history?f[status]=unwatched&limit=20",
                status: unwatched.status,
                payload: unwatched.payload
            )
            await report.line("Q2 | total=\(unwatched.value.total) | counts: \(countsText(unwatched.value.counts))")
            if let entry = unwatched.value.entries.first(where: { $0.view.releaseEpisodeID == episodeID }) {
                await report.line("Q2 found under unwatched: \(describe(entry))")
                let excerpt = fragment(of: unwatched.payload, around: episodeID, window: 700)
                await report.line("Q2 entry verbatim from the body: \(excerpt)")
            } else {
                await report.line("Q2 NOT among the first \(unwatched.value.entries.count) unwatched entries")
            }
        } catch {
            await logFailure(report, "Q2 list", "GET /views/history?f[status]=unwatched", error)
        }

        do {
            let today = try await client.watchHistory(token: token, period: .today, limit: 5)
            await report.line(
                "Q2 period filter | GET /views/history?f[period]=today&limit=5 | status \(today.status)"
                    + " | total=\(today.value.total) | counts: \(countsText(today.value.counts))"
            )
        } catch {
            await logFailure(report, "Q2 period filter", "GET /views/history?f[period]=today", error)
        }
    }

    // MARK: - Q3

    /// Reads the record back through every read endpoint and records what each one answers.
    static func checkReads(
        _ client: AniLibertyClient,
        token: String,
        releaseID: Int,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async {
        do {
            let list = try await client.watchTimecodes(token: token)
            await log(report, "Q3 list", "GET /views/timecodes", status: list.status, payload: list.payload)
            if let record = list.value.first(where: { $0.releaseEpisodeID == episodeID }) {
                await report.line(
                    "Q3 triple for the target: [\"\(record.releaseEpisodeID)\", \(record.time), \(record.isWatched)]"
                )
            } else {
                await report.line("Q3 target NOT in the \(list.value.count) records of /views/timecodes")
            }
        } catch {
            await logFailure(report, "Q3 list", "GET /views/timecodes", error)
        }

        do {
            let single = try await client.episodeWatchView(releaseEpisodeID: episodeID, token: token)
            await log(
                report,
                "Q3 episode",
                "GET /anime/releases/episodes/\(episodeID)/timecode",
                status: single.status,
                payload: single.payload
            )
        } catch {
            await logFailure(report, "Q3 episode", "GET /anime/releases/episodes/<id>/timecode", error)
        }

        do {
            let views = try await client.releaseWatchViews(idOrAlias: String(releaseID), token: token)
            let match = views.value.first { $0.releaseEpisodeID == episodeID }
            await report.line(
                "Q3 release | GET /anime/releases/\(releaseID)/episodes/timecodes | status \(views.status)"
                    + " | \(views.value.count) rows | target: \(match.map(describe) ?? "absent")"
            )
        } catch {
            await logFailure(report, "Q3 release", "GET /anime/releases/<id>/episodes/timecodes", error)
        }
    }

    // MARK: - Q4

    /// Marks the episode finished, checks both history filters, then moves it backwards.
    ///
    /// The history reads are the authority here: the per-episode endpoint is documented to answer from a
    /// one-to-two-minute cache, so it is not expected to show the new state immediately.
    static func checkWatched(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async -> Set<String> {
        var written: Set<String> = []
        let update = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 300, isWatched: true)
        do {
            let result = try await client.updateWatchTimecodes([update], token: token)
            await log(
                report,
                "Q4 write",
                "POST /views/timecodes {time:300,is_watched:true}",
                status: result.status,
                payload: result.payload
            )
            if result.isAccepted {
                written.insert(episodeID)
            }
        } catch {
            await logFailure(report, "Q4 write", "POST /views/timecodes", error)
        }

        await readHistory(
            client,
            token: token,
            HistoryRead(label: "Q4 watched", status: .watched, episodeID: episodeID),
            report: report
        )
        await readHistory(
            client,
            token: token,
            HistoryRead(label: "Q4 unwatched", status: .unwatched, episodeID: episodeID),
            report: report
        )

        let back = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 60, isWatched: false)
        do {
            let result = try await client.updateWatchTimecodes([back], token: token)
            await report.line(
                "Q4 write backwards | POST /views/timecodes {time:60,is_watched:false}"
                    + " | status \(result.status) | \(result.payload.count) bytes"
            )
        } catch {
            await logFailure(report, "Q4 write backwards", "POST /views/timecodes", error)
        }

        await readHistory(
            client,
            token: token,
            HistoryRead(label: "Q4 after backwards", status: .unwatched, episodeID: episodeID),
            report: report
        )
        return written
    }

    /// Reads one filtered history page and says whether the target is on it.
    static func readHistory(
        _ client: AniLibertyClient,
        token: String,
        _ read: HistoryRead,
        report: ProgressSyncSpikeReport
    ) async {
        do {
            let page = try await client.watchHistory(token: token, status: read.status, limit: 20)
            await report.line(
                "\(read.label) | GET /views/history?f[status]=\(read.status.rawValue)&limit=20 | status \(page.status)"
                    + " | total=\(page.value.total) | counts: \(countsText(page.value.counts))"
            )
            if let entry = page.value.entries.first(where: { $0.view.releaseEpisodeID == read.episodeID }) {
                await report.line("\(read.label) target present: \(describe(entry))")
            } else {
                await report.line("\(read.label) target absent from the first \(page.value.entries.count) entries")
            }
        } catch {
            await logFailure(report, read.label, "GET /views/history?f[status]=\(read.status.rawValue)", error)
        }
    }

    // MARK: - Q5

    /// Proves the write throttle, then the two limits: ten seconds and a thousand elements.
    static func checkCadence(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async {
        await report.line("Q5 | waiting 11 s so the ten-second window is clear")
        try? await Task.sleep(for: .seconds(11))

        var accepted = 0
        for (index, time) in [400.0, 500.0, 600.0].enumerated() {
            if index > 0 {
                try? await Task.sleep(for: .seconds(2.5))
            }
            let update = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: time, isWatched: false)
            do {
                let result = try await client.updateWatchTimecodes([update], token: token)
                if result.isAccepted {
                    accepted += 1
                }
                await report.line(
                    "Q5 write #\(index + 1) | POST /views/timecodes {time:\(time)} | status \(result.status)"
                        + " | \(result.payload.count) bytes"
                )
            } catch {
                await logFailure(report, "Q5 write #\(index + 1)", "POST /views/timecodes", error)
            }
        }
        await report.line("Q5 | \(accepted) of 3 writes answered 2xx; now reading back")

        do {
            let list = try await client.watchTimecodes(token: token)
            let record = list.value.first { $0.releaseEpisodeID == episodeID }
            await report.line(
                "Q5 after three writes 2.5 s apart | /views/timecodes says: \(record.map { describe($0) } ?? "absent")"
            )
        } catch {
            await logFailure(report, "Q5 read-back", "GET /views/timecodes", error)
        }

        do {
            let single = try await client.episodeWatchView(releaseEpisodeID: episodeID, token: token)
            await report.line("Q5 per-episode endpoint (cached 1–2 min) says: \(describe(single.value))")
        } catch {
            await logFailure(report, "Q5 read-back", "GET episodes/<id>/timecode", error)
        }

        await report.line("Q5 | waiting 11 s, then writing 700 to see the window reopen")
        try? await Task.sleep(for: .seconds(11))
        do {
            let update = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 700, isWatched: false)
            let result = try await client.updateWatchTimecodes([update], token: token)
            await report.line("Q5 write after the window | POST /views/timecodes {time:700} | status \(result.status)")
            let list = try await client.watchTimecodes(token: token)
            let record = list.value.first { $0.releaseEpisodeID == episodeID }
            await report.line("Q5 after the window | /views/timecodes says: \(record.map { describe($0) } ?? "absent")")
        } catch {
            await logFailure(report, "Q5 write after the window", "POST /views/timecodes", error)
        }

        await checkBatchLimit(client, token: token, episodeID: episodeID, report: report)
    }

    /// Sends 1001 elements — one over the documented maximum — all for the same episode.
    ///
    /// Duplicates of one episode collapse to the last, so the request cannot leave a thousand records behind
    /// even if the service accepts it; whatever it does, the cleanup deletes the episode afterwards.
    static func checkBatchLimit(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async {
        let updates = (0 ..< 1001).map { index in
            WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 800 + Double(index), isWatched: false)
        }
        do {
            let result = try await client.updateWatchTimecodes(updates, token: token)
            await log(
                report,
                "Q5 batch",
                "POST /views/timecodes with 1001 elements (documented maximum is 1000)",
                status: result.status,
                payload: result.payload,
                limit: 400
            )
        } catch {
            await logFailure(report, "Q5 batch", "POST /views/timecodes with 1001 elements", error)
        }
    }

    // MARK: - Q6

    /// Sends the refusals the sync layer has to map: a wrong episode, a malformed one, no token, a bad token.
    static func checkRefusals(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        report: ProgressSyncSpikeReport
    ) async -> Set<String> {
        var written: Set<String> = []

        let ghost = WatchTimecodeUpdate(releaseEpisodeID: ghostEpisodeID, time: 10, isWatched: false)
        let ghostAccepted = await send(
            ghost,
            client: client,
            token: token,
            label: "Q6 unknown episode (all-zero uuid)",
            report: report
        )
        if ghostAccepted {
            written.insert(ghostEpisodeID)
        }

        let malformed = WatchTimecodeUpdate(releaseEpisodeID: malformedEpisodeID, time: 10, isWatched: false)
        if await send(malformed, client: client, token: token, label: "Q6 malformed id", report: report) {
            written.insert(malformedEpisodeID)
        }

        let valid = WatchTimecodeUpdate(releaseEpisodeID: episodeID, time: 10, isWatched: false)
        _ = await send(valid, client: client, token: nil, label: "Q6 no Authorization header", report: report)
        _ = await send(valid, client: client, token: "spike-not-a-real-token", label: "Q6 bogus token", report: report)

        do {
            _ = try await client.watchTimecodes(token: nil)
            await report.line("Q6 read without a token | GET /views/timecodes | answered 2xx, which was not expected")
        } catch {
            await logFailure(report, "Q6 read without a token", "GET /views/timecodes", error)
        }
        return written
    }

    /// Sends one update and records the answer.
    ///
    /// - Returns: `true` when the write was accepted, so the caller can schedule its deletion.
    static func send(
        _ update: WatchTimecodeUpdate,
        client: AniLibertyClient,
        token: String?,
        label: String,
        report: ProgressSyncSpikeReport
    ) async -> Bool {
        do {
            let result = try await client.updateWatchTimecodes([update], token: token)
            await log(
                report,
                label,
                "POST /views/timecodes {release_episode_id:\(update.releaseEpisodeID),time:\(update.time)}",
                status: result.status,
                payload: result.payload,
                limit: 400
            )
            return result.isAccepted
        } catch {
            await logFailure(report, label, "POST /views/timecodes", error)
            return false
        }
    }
}
