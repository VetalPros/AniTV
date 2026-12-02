import SwiftUI

/// One top-level row of «Настройки», drawn as the second level of the screen.
///
/// The section is also the navigation path element: the shell holds `[SettingsSection]` above the tabs, so an
/// open section survives a switch to «Главная» the same way an open release does (`ShellNavigationState`).
/// Everything a page needs to draw itself — its title, its symbol and the prose beside it — lives here, so a
/// new section is one case and four strings, not another screen.
enum SettingsSection: String, CaseIterable, Hashable, Identifiable {
    case playback
    case sync
    case appearance
    case about

    var id: String {
        rawValue
    }

    /// Row identifier of the section in the root list.
    var rowIdentifier: String {
        "settings.section.\(rawValue)"
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .playback: "settings.section.playback"
        case .sync: "settings.section.sync"
        case .appearance: "settings.section.appearance"
        case .about: "settings.section.about"
        }
    }

    /// The prose under the tile: why the section exists, in one sentence.
    var explanationKey: LocalizedStringKey {
        switch self {
        case .playback: "settings.playback.explanation"
        case .sync: "settings.sync.explanation"
        case .appearance: "settings.appearance.explanation"
        case .about: "settings.about.explanation"
        }
    }

    var symbol: SettingsTileSymbol {
        switch self {
        case .playback: .symbol("play.rectangle.fill")
        case .sync: .symbol("arrow.triangle.2.circlepath")
        case .appearance: .symbol("rectangle.on.rectangle")
        case .about: .symbol("info.circle.fill")
        }
    }
}

/// What the square tile beside a page draws: the app's own «AL» monogram on the root, a section symbol below.
enum SettingsTileSymbol: Hashable {
    case monogram
    case symbol(String)
}
