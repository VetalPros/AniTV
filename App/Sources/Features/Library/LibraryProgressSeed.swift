import AniLibertyKit
import Foundation

/// Deterministic «Продолжить просмотр» records a UI test can launch with (`-uiTestingSeedProgress`).
///
/// The seeding is synchronous and runs from ``AniTVApp/init()``, before the view tree exists, so the library
/// rail cannot read the store ahead of it — the race a `Task` in the shell's `.task` would have.
///
/// The rail resolves its posters from the service by alias, so the fixtures are aliases that exist there
/// (`bleach`, `hunter-x-hunter`, `demons-crest`). The test asserts the cards and the progress bar, not the
/// titles: those belong to the service and may be renamed without any code changing.
///
/// Only a launch argument reaches this: a production launch never writes a position.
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
    }

    private static let fixtures: [Fixture] = [
        Fixture(
            alias: "bleach",
            title: "Блич",
            episodeID: identifier("A1000000-0000-4000-8000-000000000001"),
            position: 900,
            duration: 1440,
            ordinal: 3,
            age: 0
        ),
        Fixture(
            alias: "hunter-x-hunter",
            title: "Хантер х Хантер",
            episodeID: identifier("A1000000-0000-4000-8000-000000000002"),
            position: 300,
            duration: 1400,
            ordinal: 12,
            age: 120
        ),
        Fixture(
            alias: "demons-crest",
            title: "Герб демонов",
            episodeID: identifier("A1000000-0000-4000-8000-000000000003"),
            position: 1200,
            duration: 1450,
            ordinal: 7,
            age: 240
        ),
    ]

    /// Writes the fixtures into the same domain ``PlaybackProgressStore`` reads, and nothing when the launch
    /// argument is absent.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    static func applyIfAsked(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(argument) else {
            return
        }
        let now = Date()
        for fixture in fixtures {
            let record = PlaybackProgress(
                releaseAlias: fixture.alias,
                episodeID: fixture.episodeID,
                position: fixture.position,
                duration: fixture.duration,
                updatedAt: now.addingTimeInterval(-fixture.age),
                releaseTitle: fixture.title,
                posterURL: nil,
                episodeOrdinal: fixture.ordinal
            )
            guard let data = try? JSONEncoder().encode([record]) else {
                continue
            }
            UserDefaults.standard.set(data, forKey: PlaybackProgressStore.storageKey(forReleaseAlias: fixture.alias))
        }
    }

    /// A fixed UUID, so a rerun overwrites the same episode instead of adding a second record to it.
    private static func identifier(_ raw: String) -> UUID {
        UUID(uuidString: raw) ?? UUID()
    }
}
