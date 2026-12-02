import AniLibertyKit
import Foundation

/// The end of the run: deleting every record it wrote and proving the account is back to its old state.
///
/// The cleanup is the part that protects the account, so it is deliberately verbose: the DELETE answer, the
/// history read and a two-minute poll of `/views/timecodes` all go into the report.
extension ProgressSyncSpike {
    // MARK: - Cleanup

    /// Deletes everything the run wrote and confirms the records are gone.
    static func cleanUp(
        _ client: AniLibertyClient,
        token: String,
        episodeID: String,
        written: Set<String>,
        report: ProgressSyncSpikeReport
    ) async {
        let ids = written.sorted()
        guard !ids.isEmpty else {
            await report.line("cleanup | nothing was written, nothing to delete")
            return
        }
        let elements = ids.map { #"{"release_episode_id":"\#($0)"}"# }
        await report
            .line("cleanup | DELETE /accounts/users/me/views/timecodes | body [\(elements.joined(separator: ","))]")
        do {
            let result = try await client.deleteWatchTimecodes(ids, token: token)
            await log(
                report,
                "cleanup answer",
                "DELETE /views/timecodes",
                status: result.status,
                payload: result.payload
            )
        } catch {
            await report.line("cleanup | DELETE failed at the transport level: \(error)")
        }

        do {
            let list = try await client.watchTimecodes(token: token)
            let stillThere = ids.filter { id in list.value.contains { $0.releaseEpisodeID == id } }
            await report.line(
                "cleanup | GET /views/timecodes | status \(list.status) | \(list.value.count) records"
                    + " | still present: \(stillThere.isEmpty ? "none" : stillThere.joined(separator: ", "))"
            )
        } catch {
            await report.line("cleanup | read-back of /views/timecodes failed: \(error)")
        }

        do {
            let history = try await client.watchHistory(token: token, limit: 50)
            let stillThere = history.value.entries.contains { written.contains($0.view.releaseEpisodeID) }
            await report.line(
                "cleanup | GET /views/history?limit=50 | status \(history.status) | total=\(history.value.total)"
                    + " | target still in history: \(stillThere)"
            )
        } catch {
            await report.line("cleanup | read-back of /views/history failed: \(error)")
        }

        do {
            let one = try await client.episodeWatchView(releaseEpisodeID: episodeID, token: token)
            await report.line(
                "cleanup | per-episode endpoint still answers status \(one.status): time=\(one.value.time)"
                    + " is_watched=\(one.value.isWatched) (the service caches this endpoint for 1–2 minutes)"
            )
        } catch {
            await report.line("cleanup | per-episode endpoint after DELETE: \(describe(error))")
        }

        await confirmDeletion(client, token: token, ids: ids, report: report)
    }

    /// Re-reads `/views/timecodes` for up to two minutes, so «the record is gone» means the service says so.
    ///
    /// The first run saw a deleted record still listed a few hundred milliseconds later while the history was
    /// already empty, which is either a cache or a delayed delete; polling tells the two apart.
    static func confirmDeletion(
        _ client: AniLibertyClient,
        token: String,
        ids: [String],
        report: ProgressSyncSpikeReport
    ) async {
        let delays = [0, 5, 15, 30, 60]
        var remaining = ids
        for (index, delay) in delays.enumerated() {
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            do {
                let list = try await client.watchTimecodes(token: token)
                remaining = ids.filter { id in list.value.contains { $0.releaseEpisodeID == id } }
                await report.line(
                    "cleanup read-back #\(index + 1) after \(delay)s | GET /views/timecodes | status \(list.status)"
                        + " | \(list.value.count) records | still present: "
                        + (remaining.isEmpty ? "none" : remaining.joined(separator: ", "))
                )
                if remaining.isEmpty {
                    return
                }
            } catch {
                await report.line("cleanup read-back #\(index + 1) after \(delay)s failed: \(error)")
            }
        }

        await report.line("cleanup | the record survived every read-back, deleting it once more")
        do {
            let result = try await client.deleteWatchTimecodes(remaining, token: token)
            await log(
                report,
                "cleanup retry answer",
                "DELETE /views/timecodes",
                status: result.status,
                payload: result.payload
            )
            try? await Task.sleep(for: .seconds(10))
            let list = try await client.watchTimecodes(token: token)
            let stillThere = remaining.filter { id in list.value.contains { $0.releaseEpisodeID == id } }
            await report.line(
                "cleanup retry read-back | \(list.value.count) records | still present: "
                    + (stillThere.isEmpty ? "none" : stillThere.joined(separator: ", "))
            )
        } catch {
            await report.line("cleanup retry | failed: \(describe(error))")
        }
    }
}
