import AniLibertyKit
import Observation

/// Navigation paths of the sidebar sections, owned by the shell and not by the sections themselves
/// (ADR 0028 §7).
///
/// `TabView` is free to destroy the content of a tab that is not selected, and a `@State` path inside that
/// content dies with it: that is how an open release used to disappear the moment the viewer looked at
/// «Настройки» and came back. Holding the paths above the tabs makes a section survive its own view being
/// recreated, which is the behavioural difference the routing tests of `NavigationStateUITests` measure.
///
/// «Медиатека» gets its own path for the same reason: a release opened from a library rail belongs to that
/// section's back path, not to «Главная»'s.
@MainActor
@Observable
final class ShellNavigationState {
    var home: [ReleaseRoute] = []
    var search: [ReleaseRoute] = []
    var catalog: [ReleaseRoute] = []
    /// «Расписание» has its own stack because a schedule card opens the release detail: the week stays behind
    /// it and Back returns to the rail the viewer came from, not to whatever «Главная» last pushed.
    var schedule: [ReleaseRoute] = []
    var library: [ReleaseRoute] = []
    var profile: [ReleaseRoute] = []
    /// «Настройки» is two levels since the redesign: the root list of sections and an open section. The path
    /// lives here for the same reason as the others — a switch to «Главная» must not close the section.
    var settings: [SettingsSection] = []
}
