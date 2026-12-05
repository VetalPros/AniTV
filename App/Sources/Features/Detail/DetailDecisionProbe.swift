import AniLibertyKit
import SwiftUI

/// Invisible marker that tells a UI test what the detail screen decided (`-uiTestingDetailProbe`).
///
/// The continuation rules are numbers, not looks: whether «Продолжить» exists, which episode it
/// resumes and where «Смотреть» leads. The element carries all of them in one accessibility value,
/// the same shape as `PlayerEpisodeProbe`:
///
/// ```
/// resume=2;position=900;play=4;picker=4;first=1
/// ```
///
/// `resume=none` and `position=0` mean there is no real pause. It is built only when a test asks for
/// it, so nothing about it reaches a viewer's screen.
struct DetailDecisionProbe: View {
    /// Identifier a test looks the element up by.
    static let identifier = "detail.decisionProbe"

    let model: ReleaseDetailViewModel

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier(Self.identifier)
            .accessibilityValue(Text(verbatim: value))
    }

    /// The whole decision as one string.
    var value: String {
        let resumeOrdinal = model.resumeProgress
            .flatMap { model.episode(for: $0) }
            .map(\.ordinal)
        let pickerOrdinal = model.pickerInitialEpisodeID.flatMap { id in
            model.episodes.first { $0.id == id }?.ordinal
        }
        return "resume=\(resumeOrdinal.map(String.init) ?? "none")"
            + ";position=\(Int(model.resumeProgress?.position ?? 0))"
            + ";play=\(model.playableEpisode?.ordinal ?? -1)"
            + ";picker=\(pickerOrdinal.map(String.init) ?? "-1")"
            + ";first=\(model.playableEpisodes.first?.ordinal ?? -1)"
    }
}
