import AniLibertyKit

/// One weekday of the airing week, as «Расписание» draws it.
struct WeekDaySchedule: Identifiable, Equatable {
    /// ISO-8601 weekday, `1` Monday through `7` Sunday.
    let day: Int
    /// Releases airing that day, in the order the service sent them.
    let releases: [Release]

    var id: Int {
        day
    }
}

/// Turns the service's flat week into the rails «Расписание» draws.
///
/// `GET /api/v1/anime/schedule/week` answers one entry per release with the weekday inside the embedded
/// release (`publish_day.value`), in no useful order, so the screen groups by that number instead of relying on
/// the array. Days without entries are dropped here rather than drawn empty: a weekday header over nothing
/// would promise a rail that is not there.
enum WeekSchedule {
    /// Weekday numbers of a week, Monday first — the order Russian and English readers both expect.
    static let weekdays = 1 ... 7

    /// Groups `entries` into non-empty weekdays, Monday first, keeping the service's order inside a day.
    ///
    /// An entry whose release carries no usable `publish_day` cannot be placed on a weekday at all, so it is
    /// left out instead of being guessed into one.
    ///
    /// - Parameter entries: The week as the service sent it.
    /// - Returns: Only the weekdays that have at least one release, in weekday order.
    static func days(from entries: [ScheduleEntry]) -> [WeekDaySchedule] {
        let placed = entries.compactMap { entry -> (day: Int, release: Release)? in
            guard let day = entry.release.publishDay?.value, weekdays.contains(day) else { return nil }
            return (day, entry.release)
        }
        return weekdays.compactMap { day in
            let releases = placed.filter { $0.day == day }.map(\.release)
            return releases.isEmpty ? nil : WeekDaySchedule(day: day, releases: releases)
        }
    }
}
