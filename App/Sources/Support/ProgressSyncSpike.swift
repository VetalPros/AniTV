import AniLibertyKit
import Foundation

/// Diagnostic run that proves the account progress endpoints work before the player starts using them.
///
/// The session token lives in the simulator's Keychain and cannot be read from outside the app, so this run
/// has to happen inside the app: `-uiTestingProgressSyncSpike` makes ``startIfRequested()`` fire once at launch
/// and it talks to the service through ``AniLibertyClient``'s public progress API, recording every request,
/// status and answer in ``ProgressSyncSpikeReport``. It touches one episode of a release that has no progress
/// on any episode, and deletes every record it wrote before it ends.
///
/// Nothing here runs without the launch argument: this is the proof of the endpoints, not the sync layer the
/// player uses (`ProgressSyncService` owns that).
enum ProgressSyncSpike {
    /// Launch argument that runs the spike. No production launch passes it, so it never fires for a viewer.
    static let argument = "-uiTestingProgressSyncSpike"

    /// Launch argument that only deletes the given episode records (`-uiTestingProgressSpikeCleanup <uuid>[,<uuid>]`),
    /// the escape hatch for a run that was interrupted before its own cleanup.
    static let cleanupArgument = "-uiTestingProgressSpikeCleanup"

    /// Writes requested by the run that may still exist on the account; the cleanup deletes exactly these.
    static let ghostEpisodeID = "00000000-0000-0000-0000-000000000000"
    static let malformedEpisodeID = "not-a-uuid"

    /// Starts the run when this process was launched for it.
    ///
    /// - Parameter arguments: Process arguments; injectable so the rule stays testable.
    static func startIfRequested(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if let flag = arguments.firstIndex(of: cleanupArgument), arguments.index(after: flag) < arguments.endIndex {
            let ids = arguments[arguments.index(after: flag)].split(separator: ",").map(String.init)
            Task { await runCleanup(ids) }
            return
        }
        guard arguments.contains(argument) else {
            return
        }
        Task {
            let report = ProgressSyncSpikeReport()
            await report.section("Progress sync spike")
            await report.line("log file: \(ProgressSyncSpikeReport.location)")
            await report.line("app: \(bundleVersion)")
            do {
                try await run(report)
            } catch {
                await report.line("run failed: \(error)")
            }
            await report.section("END")
            await report.line("SPIKE COMPLETE")
        }
    }

    /// Deletes the given episode records and proves they are gone.
    ///
    /// This exists so an interrupted run cannot leave a record on the account: the argument names the
    /// identifiers, the cleanup deletes exactly them and polls `/views/timecodes` until they disappear.
    ///
    /// - Parameter ids: Release episode identifiers to delete.
    private static func runCleanup(_ ids: [String]) async {
        let report = ProgressSyncSpikeReport()
        await report.section("Progress spike cleanup")
        await report.line("ids: \(ids.joined(separator: ", "))")
        guard let token = try? await AuthTokenStoreFactory.make().load(), !token.isEmpty else {
            await report.line("auth | no session token in the Keychain")
            await report.line("SPIKE COMPLETE")
            return
        }
        let client = AniLibertyClient()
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
            await logFailure(report, "cleanup answer", "DELETE /views/timecodes", error)
        }
        await confirmDeletion(client, token: token, ids: ids, report: report)
        do {
            let history = try await client.watchHistory(token: token, limit: 50)
            let stillThere = history.value.entries.contains { ids.contains($0.view.releaseEpisodeID) }
            await report.line(
                "cleanup | GET /views/history?limit=50 | total=\(history.value.total)"
                    + " | still in history: \(stillThere)"
            )
        } catch {
            await logFailure(report, "cleanup history", "GET /views/history", error)
        }
        await report.section("END")
        await report.line("SPIKE COMPLETE")
    }

    // MARK: - Orchestration

    private static func run(_ report: ProgressSyncSpikeReport) async throws {
        guard let token = try? await AuthTokenStoreFactory.make().load(), !token.isEmpty else {
            await report.line("auth | no session token in the Keychain: sign the simulator in, then launch again")
            return
        }
        await report.line("auth | session token present, value never logged")

        let client = AniLibertyClient()
        let known = try await baseline(client, token: token, report: report)
        let (release, episode) = try await chooseTarget(client, known: known, report: report)
        let episodeID = episode.id.uuidString.lowercased()

        await report.section("Q1 POST accepts our release_episode_id")
        var written = await writeFirst(client, token: token, episodeID: episodeID, report: report)

        await report.section("Q2 the record in GET /views/history")
        await checkHistory(client, token: token, episodeID: episodeID, report: report)

        await report.section("Q3 reads: /views/timecodes and the episode endpoints")
        await checkReads(
            client,
            token: token,
            releaseID: release.id,
            episodeID: episodeID,
            report: report
        )

        await report.section("Q4 is_watched: true and back")
        let watchedWrites = await checkWatched(client, token: token, episodeID: episodeID, report: report)
        written.formUnion(watchedWrites)

        await report.section("Q5 write cadence and batch size")
        await checkCadence(client, token: token, episodeID: episodeID, report: report)

        await report.section("Q6 refusals")
        let refusedWrites = await checkRefusals(client, token: token, episodeID: episodeID, report: report)
        written.formUnion(refusedWrites)

        await report.section("cleanup")
        await cleanUp(client, token: token, episodeID: episodeID, written: written, report: report)
    }

    // MARK: - Starting point

    /// Reads what the account already holds, before the spike changes anything.
    private static func baseline(
        _ client: AniLibertyClient,
        token: String,
        report: ProgressSyncSpikeReport
    ) async throws -> Set<String> {
        let timecodes = try await client.watchTimecodes(token: token)
        await log(
            report,
            "baseline",
            "GET /accounts/users/me/views/timecodes",
            status: timecodes.status,
            payload: timecodes.payload
        )
        await report.line("baseline | records with progress: \(timecodes.value.count)")
        if let sample = timecodes.value.first {
            await report
                .line(
                    "baseline | one triple verbatim: \(fragment(of: timecodes.payload, around: sample.releaseEpisodeID, window: 60))"
                )
        }

        let history = try await client.watchHistory(token: token, limit: 5)
        await report.line(
            "baseline | GET /views/history?limit=5 | status \(history.status) | total=\(history.value.total)"
                + " | counts: \(countsText(history.value.counts))"
        )
        return Set(timecodes.value.map(\.releaseEpisodeID))
    }

    /// Finds a release with playable episodes that has no progress on any of them.
    ///
    /// Deep catalogue pages are used on purpose: they hold releases nobody is watching right now, and the
    /// account's own `/views/timecodes` list is the authority on what the owner has started.
    private static func chooseTarget(
        _ client: AniLibertyClient,
        known: Set<String>,
        report: ProgressSyncSpikeReport
    ) async throws -> (release: Release, episode: Episode) {
        var detailCalls = 0
        for page in 40 ... 44 {
            let catalog = try await client.catalog(page: page, limit: 20)
            for item in catalog.releases.prefix(5) {
                guard detailCalls < 6 else {
                    throw SpikeFailure.noSafeTarget
                }
                detailCalls += 1
                let detail = try await client.release(idOrAlias: String(item.id))
                let episodeIDs = Set(detail.episodes.map { $0.id.uuidString.lowercased() })
                let overlap = episodeIDs.intersection(known).count
                await report.line(
                    "candidate | catalogue page \(page): release \(detail.id) «\(detail.name.main)»"
                        + " with \(detail.episodes.count) episodes, \(overlap) already in progress"
                )
                guard let episode = detail.episodes.min(by: { $0.ordinal < $1.ordinal }), overlap == 0 else {
                    continue
                }
                await report.line(
                    "target | release \(detail.id) «\(detail.name.main)» alias=\(detail.alias)"
                        + " | episode \(episodeIDText(episode.id)) ordinal=\(episode.ordinal)"
                        + " | no episode of this release has progress: confirmed"
                )
                return (detail, episode)
            }
        }
        throw SpikeFailure.noSafeTarget
    }

    // MARK: - Shared helpers

    /// Appends one request/answer pair, with the body shortened but never reworded.
    static func log(
        _ report: ProgressSyncSpikeReport,
        _ label: String,
        _ call: String,
        status: Int,
        payload: Data,
        limit: Int = 1200
    ) async {
        let body = payload.isEmpty ? "<empty body>" : String(bytes: payload.prefix(limit), encoding: .utf8) ?? ""
        let suffix = payload.count > limit ? " …(truncated, \(payload.count) bytes)" : ""
        await report.line("\(label) | \(call) | status \(status) | \(payload.count) bytes | \(body)\(suffix)")
    }

    /// Appends a failure with its HTTP status when it has one.
    static func logFailure(
        _ report: ProgressSyncSpikeReport,
        _ label: String,
        _ call: String,
        _ error: any Error
    ) async {
        await report.line("\(label) | \(call) | \(describe(error))")
    }

    /// Renders an error as its message, which carries the HTTP status for ``AniLibertyError``.
    static func describe(_ error: any Error) -> String {
        if let error = error as? AniLibertyError {
            return error.errorDescription ?? "\(error)"
        }
        return "\(error)"
    }

    /// Returns a verbatim slice of a JSON body around `needle`, for evidence that keeps every field.
    static func fragment(of payload: Data, around needle: String, window: Int) -> String {
        let text = String(bytes: payload, encoding: .utf8) ?? ""
        guard let range = text.range(of: needle) else {
            return "<\(needle) not found in the body>"
        }
        let start = text.index(range.lowerBound, offsetBy: -window, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: window, limitedBy: text.endIndex) ?? text.endIndex
        return String(text[start ..< end])
    }

    /// Renders the history counters without `Optional(…)` noise.
    static func countsText(_ counts: WatchHistoryCounts?) -> String {
        guard let counts else {
            return "<none>"
        }
        let parts = [
            "today=\(integer(counts.today))",
            "yesterday=\(integer(counts.yesterday))",
            "week=\(integer(counts.week))",
            "month=\(integer(counts.month))",
            "unwatched=\(integer(counts.unwatched))",
            "watched=\(integer(counts.watched))",
        ]
        return parts.joined(separator: " ")
    }

    /// Renders a history entry's fields, naming every one the server sent.
    static func describe(_ entry: WatchHistoryEntry) -> String {
        let episode = entry.releaseEpisode
        let release = episode?.release
        return "release_episode_id=\(entry.view.releaseEpisodeID) time=\(entry.view.time)"
            + " is_watched=\(entry.view.isWatched) updated_at=\(timestamp(entry.view.updatedAt))"
            + " | release_episode.ordinal=\(episode.map { String($0.ordinal) } ?? "nil")"
            + " name=\(episode?.name ?? "nil")"
            + " | release=\(release.map { "\($0.id)/\($0.alias)" } ?? "nil")"
            + " title=\(release?.name?.main ?? "nil")"
    }

    /// Renders a compact timecode triple as named fields.
    static func describe(_ timecode: WatchTimecode) -> String {
        "release_episode_id=\(timecode.releaseEpisodeID) time=\(timecode.time)"
            + " is_watched=\(timecode.isWatched)"
    }

    /// Renders a flat progress row.
    static func describe(_ view: EpisodeWatchView) -> String {
        "release_episode_id=\(view.releaseEpisodeID) time=\(view.time)"
            + " is_watched=\(view.isWatched) updated_at=\(timestamp(view.updatedAt))"
    }

    /// Lowercase UUID text, which is the form the service uses.
    static func episodeIDText(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    /// Renders an optional integer.
    static func integer(_ value: Int?) -> String {
        value.map(String.init) ?? "nil"
    }

    /// Renders an optional instant in ISO-8601.
    static func timestamp(_ date: Date?) -> String {
        guard let date else {
            return "nil"
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// The app's marketing version and build, so the log says which binary produced it.
    private static var bundleVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Why the run stopped before it could write anything.
enum SpikeFailure: Error {
    /// No release without progress was found in the scanned catalogue pages.
    case noSafeTarget
}
