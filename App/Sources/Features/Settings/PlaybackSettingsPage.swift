import AniLibertyKit
import SwiftUI

/// «Воспроизведение»: the switches the player reads, with the explanation under the row that needs it.
///
/// A page of its own rather than a block of ``SettingsView`` because it is the one section that keeps growing
/// with the player: every new switch is a row, a caption and a sentence of prose here, while the other sections
/// stay one control each.
struct PlaybackSettingsPage: View {
    @Binding var settings: PlaybackSettings
    /// Whether ▶❚❚ in the episode panel marks an episode; its own switch, not a player setting.
    @Binding var isEpisodeMarkingOn: Bool
    let frameRateStatus: LocalizedStringKey

    @FocusState private var focusedRow: String?

    var body: some View {
        SettingsPageScaffold(
            title: SettingsSection.playback.titleKey,
            symbol: SettingsSection.playback.symbol,
            explanation: SettingsSection.playback.explanationKey
        ) {
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                SettingsGroupLabel(title: "settings.group.defaults")

                toggle("settings.openings", title: "settings.openings", isOn: $settings.skipsOpenings)
                toggle("settings.endings", title: "settings.endings", isOn: $settings.skipsEndings)
                SettingsCaption(text: "settings.hint.caption", identifier: "settings.hint.caption")

                toggle("settings.autoplay", title: "settings.autoplay", isOn: $settings.autoplaysNextEpisode)
                SettingsCaption(text: "settings.autoplay.caption", identifier: "settings.autoplay.caption")

                // The panel's own button: the only place the gesture exists, so the caption names it instead of
                // leaving the viewer to discover it.
                SettingsGroupLabel(title: "settings.group.episodes")
                    .padding(.top, 6)

                toggle(
                    "settings.episodeMarking",
                    title: "settings.episodeMarking",
                    isOn: $isEpisodeMarkingOn
                )
                SettingsCaption(
                    text: "settings.episodeMarking.caption",
                    identifier: "settings.episodeMarking.caption"
                )

                SettingsGroupLabel(title: "settings.group.system")
                    .padding(.top, 6)

                toggle(
                    "settings.matchesFrameRate",
                    title: "settings.matchesFrameRate",
                    isOn: $settings.matchesDisplayFrameRate
                )
                SettingsCaption(
                    text: "settings.matchesFrameRate.caption",
                    identifier: "settings.matchesFrameRate.caption"
                )
                SettingsStatusLine(text: frameRateStatus, identifier: "settings.matchesFrameRate.status")
            }
            .defaultFocus($focusedRow, "settings.openings", priority: .userInitiated)
        }
    }

    private func toggle(_ identifier: String, title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        SettingsToggleRow(
            identifier: identifier,
            title: title,
            isOn: isOn.wrappedValue,
            isFocused: focusedRow == identifier
        ) {
            isOn.wrappedValue.toggle()
        }
        .focused($focusedRow, equals: identifier)
    }
}
