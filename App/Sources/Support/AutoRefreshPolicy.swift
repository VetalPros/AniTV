import Foundation

/// One place that decides how often screens refresh themselves, and how long "away" has to be before
/// coming back triggers an immediate reload.
///
/// Both auto-refreshing screens take their numbers from here, so the cadence is a product decision
/// instead of two timers that happen to agree. UI tests need to observe a real refresh within seconds,
/// so the intervals are injectable through launch arguments; production never passes them.
struct AutoRefreshPolicy: Sendable {
    /// How often a screen that is on display reloads its content.
    let interval: Duration
    /// How long the screen must have been hidden before becoming visible again forces a reload.
    let staleAfter: TimeInterval

    /// Which screen the policy is for; only the interval differs.
    enum Kind: Sendable {
        case latest
        case favorites
        case expectedToday
        /// «Медиатека»: the history and the six account rails share one cadence.
        case library
    }

    /// Launch argument that overrides ``interval`` for every screen, in seconds.
    static let intervalArgument = "-uiTestingRefreshInterval"
    /// Launch argument that overrides ``staleAfter``, in seconds.
    static let staleAfterArgument = "-uiTestingStaleAfter"

    /// Five minutes for «Самое актуальное»: a feed of fresh episodes does not change faster than that, the
    /// API document asks clients to be polite, and one request per five minutes per TV is invisible for the
    /// service while still making the rail feel live.
    static let latestInterval: Duration = .seconds(300)
    /// Three minutes for favourites: the interesting trigger there is the viewer adding a title on the
    /// site and coming back, which the visibility rule already covers; the timer only keeps a screen
    /// left open in front of somebody current.
    static let favoritesInterval: Duration = .seconds(180)
    /// Fifteen minutes for «Ожидается сегодня»: the answer is ~185 KB with `no-cache` and no validator, so
    /// the rail is fetched once per visibility activation and then on this timer — not faster, and never
    /// twice in a row. A schedule that moves twice a quarter of an hour is already generous.
    static let expectedTodayInterval: Duration = .seconds(900)
    /// Three minutes for «Медиатека»: the same cadence as the favourites it contains. Changes made inside the
    /// app arrive as notifications at once, so the timer only keeps a section left open in front of somebody
    /// current — and one cycle is six small account requests, not a feed.
    static let libraryInterval: Duration = .seconds(180)
    /// A minute away is enough for the feed behind a tab switch to have moved on; shorter and a quick
    /// look at «Каталог» would refetch for nothing.
    static let defaultStaleAfter: TimeInterval = 60
    /// The favourites change from outside this screen — the website, the heart on a release card — and a
    /// viewer who comes back wants to see them. Entering the tab re-reads the list; the three-second floor
    /// only stops a bounce between tabs from firing two requests within a second.
    static let favoritesStaleAfter: TimeInterval = 3
    /// «Медиатека» follows the favourites: coming back from a release page or from another section must
    /// re-read the lists, and three seconds is long enough that two appearances in a row cost one refresh.
    static let libraryStaleAfter: TimeInterval = 3
    /// Following the feed's own window: a return to «Главная» after a minute is a new visit for the
    /// schedule, and the 185 KB request must not fire more often than that.
    static let expectedTodayStaleAfter: TimeInterval = 60

    /// Policy for a screen.
    ///
    /// - Parameters:
    ///   - kind: Screen the policy is for.
    ///   - arguments: Process arguments; the UI-test overrides are honoured when present.
    /// - Returns: The resolved policy.
    static func make(kind: Kind, arguments: [String] = ProcessInfo.processInfo.arguments) -> AutoRefreshPolicy {
        let production: Duration
        let productionStaleAfter: TimeInterval
        switch kind {
        case .latest:
            production = latestInterval
            productionStaleAfter = defaultStaleAfter
        case .favorites:
            production = favoritesInterval
            productionStaleAfter = favoritesStaleAfter
        case .expectedToday:
            production = expectedTodayInterval
            productionStaleAfter = expectedTodayStaleAfter
        case .library:
            production = libraryInterval
            productionStaleAfter = libraryStaleAfter
        }
        let interval = seconds(for: intervalArgument, in: arguments)
            .map { Duration.seconds($0) } ?? production
        let staleAfter = seconds(for: staleAfterArgument, in: arguments) ?? productionStaleAfter
        return AutoRefreshPolicy(interval: interval, staleAfter: staleAfter)
    }

    /// Value that follows `flag` in the argument list, when it is a positive number.
    private static func seconds(for flag: String, in arguments: [String]) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1),
              let value = TimeInterval(arguments[index + 1]), value > 0
        else {
            return nil
        }
        return value
    }
}
