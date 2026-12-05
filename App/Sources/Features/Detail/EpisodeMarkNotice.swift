import SwiftUI

/// The short confirmation an episode card draws after ▶❚❚, and how long it stays.
///
/// The press changes nothing else on the screen but the bar, so the plate names the new state — «Просмотрено»
/// after a mark, «Не просмотрено» after the mark is dropped. It is drawn on the card's own preview, fades out by
/// itself and does not move anything: the card keeps its size and its neighbours keep their places.
///
/// The lifetime has a production value and a UI-test override. A screen capture of a plate that lives 1.5 s is
/// a race, so a test stretches the plate the same way it stretches the rail's return flight — the code path is
/// the same, only slower.
enum EpisodeMarkNotice: Equatable {
    /// The episode is marked watched.
    case watched
    /// The mark was dropped.
    case unwatched

    /// How long the plate stays on the card in a normal launch.
    static let productionLifetime: Duration = .milliseconds(1500)

    /// The words on the plate.
    var textKey: LocalizedStringKey {
        switch self {
        case .watched: "detail.episodeMarked"
        case .unwatched: "detail.episodeUnmarked"
        }
    }

    /// Launch argument a UI test uses to stretch the plate (`-uiTestingMarkNoticeLifetime 6`).
    static let lifetimeArgument = "-uiTestingMarkNoticeLifetime"

    /// How long the plate stays on screen in this process.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: The production lifetime, or the positive number of seconds the test asked for.
    static func lifetime(arguments: [String] = ProcessInfo.processInfo.arguments) -> Duration {
        guard let index = arguments.firstIndex(of: lifetimeArgument),
              arguments.indices.contains(index + 1),
              let seconds = Double(arguments[index + 1]),
              seconds > 0
        else {
            return productionLifetime
        }
        return .milliseconds(Int(seconds * 1000))
    }
}
