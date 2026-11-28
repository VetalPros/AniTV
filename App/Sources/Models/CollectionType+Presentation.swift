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
}
