import AniLibertyKit
import SwiftUI

/// Presentation names of the five collections, kept out of the Kit so the model stays language-neutral.
extension CollectionType {
    /// Localised name of the collection.
    var titleKey: LocalizedStringKey {
        switch self {
        case .planned: "collection.status.planned"
        case .watched: "collection.status.watched"
        case .watching: "collection.status.watching"
        case .postponed: "collection.status.postponed"
        case .abandoned: "collection.status.abandoned"
        }
    }

    /// Rail title on «Медиатека», in the owner's wording: «Смотрю», «В планах», «Просмотрено», «Отложено»,
    /// «Брошено». Deliberately not ``titleKey``: the collection menu of the release screen words «PLANNED» as
    /// «Запланировано», while the owner wants «В планах» over a library rail.
    var libraryTitleKey: LocalizedStringKey {
        switch self {
        case .planned: "library.collection.planned"
        case .watched: "library.collection.watched"
        case .watching: "library.collection.watching"
        case .postponed: "library.collection.postponed"
        case .abandoned: "library.collection.abandoned"
        }
    }
}
