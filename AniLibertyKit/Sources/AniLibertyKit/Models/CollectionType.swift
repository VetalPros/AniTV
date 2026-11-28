import Foundation

/// One of the five collections a release can be placed into.
///
/// Raw values are exactly the strings the API expects in `type_of_collection`. The Russian
/// labels («Запланировано», «Смотрю», …) are the app's business: they live in the String
/// Catalog, not in the kit, so the model stays language-neutral.
public enum CollectionType: String, Sendable, Equatable, Codable, CaseIterable {
    /// Planned to watch («Запланировано»).
    case planned = "PLANNED"
    /// Already watched («Просмотрено»).
    case watched = "WATCHED"
    /// Currently watching («Смотрю»).
    case watching = "WATCHING"
    /// Postponed («Отложено»).
    case postponed = "POSTPONED"
    /// Abandoned («Брошено»).
    case abandoned = "ABANDONED"
}
