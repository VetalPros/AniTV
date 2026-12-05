import AniLibertyKit
import Foundation

/// Deterministic «Продолжить просмотр» records a UI test can launch with (`-uiTestingSeedProgress`).
///
/// The seeding is synchronous and runs from ``AniTVApp/init()``, before the view tree exists, so the library
/// rail cannot read the store ahead of it — the race a `Task` in the shell's `.task` would have.
///
/// The rail resolves its posters from the service by alias, so the fixtures are aliases that exist there
/// (`bleach`, `hunter-x-hunter`, `demons-crest`, `one-piece`). The test asserts the cards and the progress bar,
/// not the titles: those belong to the service and may be renamed without any code changing.
///
/// One release carries **two** records on purpose: a pause in the middle of episode 3 and a finished
/// episode 4, stamped newer. That is the shape the owner's television had — the account history was
/// stamped with the device clock during a sync — and it used to hide the whole release from the rail
/// because the newest record was the finished one. The rail must choose the pause and the mix must stay
/// one card.
///
/// A second release is **watched to the end** and has no pause at all: it must stay in the rail with a full
/// bar and «Серия 5 · просмотрено» instead of a percentage, standing where it was last touched — after the
/// mixed release and before «Хантер х Хантер».
///
/// **The fixtures are guests, not history.** They live in the app's real `UserDefaults` domain — that is the
/// only domain the library reads — so every launch removes them again, with or without the argument: the sweep
/// runs first and the writing second. The sweep matches on the fixture's own `episodeID`, never on the release
/// alias, so a position a real session wrote for `bleach` (the service's own episode id) is left untouched.
enum LibraryProgressSeed {
    /// Launch argument that writes the fixtures before the app starts.
    static let argument = "-uiTestingSeedProgress"

    private struct Fixture {
        let alias: String
        let title: String
        let episodeID: UUID
        /// Position and duration give the card its bar; the fractions differ so the test can tell them apart.
        let position: Double
        let duration: Double
        let ordinal: Int
        /// How long ago the record was written, which decides the order of the rail: the newest comes first.
        let age: TimeInterval
        /// Whether the episode was watched to the end; a finished record is never a resume point.
        let isFinished: Bool
    }

    private static let fixtures: [Fixture] = [
        Fixture(
            alias: "bleach",
            title: "Блич",
            episodeID: identifier("A1000000-0000-4000-8000-000000000001"),
            position: 900,
            duration: 1440,
            ordinal: 3,
            age: 0,
            isFinished: false
        ),
        // The same release, one episode later and newer: the regression's finished-record noise.
        Fixture(
            alias: "bleach",
            title: "Блич",
            episodeID: identifier("A1000000-0000-4000-8000-000000000004"),
            position: 1440,
            duration: 1440,
            ordinal: 4,
            age: -60,
            isFinished: true
        ),
        Fixture(
            alias: "hunter-x-hunter",
            title: "Хантер х Хантер",
            episodeID: identifier("A1000000-0000-4000-8000-000000000002"),
            position: 300,
            duration: 1400,
            ordinal: 12,
            age: 120,
            isFinished: false
        ),
        // Watched to the end, with no pause at all: still a card, at the moment it was finished.
        Fixture(
            alias: "one-piece",
            title: "Ван-Пис",
            episodeID: identifier("A1000000-0000-4000-8000-000000000005"),
            position: 1440,
            duration: 1440,
            ordinal: 5,
            age: 60,
            isFinished: true
        ),
        Fixture(
            alias: "demons-crest",
            title: "Герб демонов",
            episodeID: identifier("A1000000-0000-4000-8000-000000000003"),
            position: 1200,
            duration: 1450,
            ordinal: 7,
            age: 240,
            isFinished: false
        ),
    ]

    /// Episode every fixture must be told apart from when the sweep is checked: one a real session would have
    /// written for the same title, with the service's own identifier.
    private static let foreignEpisodeID = identifier("B1000000-0000-4000-8000-000000000001")

    // MARK: Entry point

    /// Cleans the fixture records a previous run left behind, then writes them again when the launch argument
    /// is present.
    ///
    /// Called from ``AniTVApp/init()`` on every launch: a normal launch only sweeps, so the fixtures cannot
    /// outlive the app (the report that started this: three seeded records showed up as the viewer's history).
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    static func prepare(arguments: [String] = ProcessInfo.processInfo.arguments) {
        sweepFixtures()
        guard arguments.contains(argument) else {
            return
        }
        writeFixtures()
    }

    /// Whether `arguments` ask for the fixtures to be written.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the seeding argument is present.
    static func isRequested(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(argument)
    }

    // MARK: Sweep

    /// Removes the fixture records from the store, and nothing else.
    ///
    /// A title may legitimately have both a fixture and a real record: the fixture is dropped by its episode id
    /// and the real position stays in the same slot. A slot that is left empty is removed rather than rewritten.
    static func sweepFixtures() {
        for alias in Set(fixtures.map(\.alias)) {
            let key = PlaybackProgressStore.storageKey(forReleaseAlias: alias)
            guard let data = UserDefaults.standard.data(forKey: key),
                  let records = try? JSONDecoder().decode([PlaybackProgress].self, from: data)
            else {
                continue
            }
            let kept = kept(from: records)
            guard kept.count != records.count else {
                continue
            }
            if kept.isEmpty {
                UserDefaults.standard.removeObject(forKey: key)
            } else if let encoded = try? JSONEncoder().encode(kept) {
                UserDefaults.standard.set(encoded, forKey: key)
            }
        }
    }

    /// The records a sweep keeps: every record whose episode is not one of the fixtures.
    ///
    /// - Parameter records: Records read from one release's slot.
    /// - Returns: The records that do not belong to the fixtures.
    static func kept(from records: [PlaybackProgress]) -> [PlaybackProgress] {
        let ours = Set(fixtures.map(\.episodeID))
        return records.filter { !ours.contains($0.episodeID) }
    }

    /// Self-check of ``kept(from:)`` for the hidden UI-test probe.
    ///
    /// The pair is one fixture and one record a real session would have written for the same title: only the
    /// second may survive. A filter that matched by alias would answer `2->0`; matching by episode id answers
    /// `2->1`. It runs on a value in memory, so checking it never touches the simulator's store.
    static var sweepCheckValue: String {
        guard let fixture = fixtures.first else {
            return "-"
        }
        let foreign = PlaybackProgress(
            releaseAlias: fixture.alias,
            episodeID: foreignEpisodeID,
            position: 120,
            duration: fixture.duration
        )
        return "2->\(kept(from: [record(for: fixture), foreign]).count)"
    }

    // MARK: Writing

    /// Writes the fixtures into the same domain ``PlaybackProgressStore`` reads.
    ///
    /// Records are grouped by release, because one release may own more than one record and each
    /// alias has exactly one slot in the store. A naive per-fixture write would keep only the last.
    private static func writeFixtures() {
        let now = Date()
        for (alias, group) in Dictionary(grouping: fixtures, by: \.alias) {
            let records = group.map { record(for: $0, now: now) }
            guard let data = try? JSONEncoder().encode(records) else {
                continue
            }
            UserDefaults.standard.set(data, forKey: PlaybackProgressStore.storageKey(forReleaseAlias: alias))
        }
    }

    private static func record(for fixture: Fixture, now: Date = .now) -> PlaybackProgress {
        PlaybackProgress(
            releaseAlias: fixture.alias,
            episodeID: fixture.episodeID,
            position: fixture.position,
            duration: fixture.duration,
            updatedAt: now.addingTimeInterval(-fixture.age),
            releaseTitle: fixture.title,
            posterURL: nil,
            episodeOrdinal: fixture.ordinal,
            isFinished: fixture.isFinished
        )
    }

    /// A fixed UUID, so a rerun overwrites the same episode instead of adding a second record to it.
    private static func identifier(_ raw: String) -> UUID {
        UUID(uuidString: raw) ?? UUID()
    }
}
