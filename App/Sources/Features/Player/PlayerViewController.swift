import AniLibertyKit
import AVFoundation
import SwiftUI
import UIKit

/// Thin SwiftUI wrapper around the app's player layer.
///
/// The player itself is the system `AVPlayerViewController` (`QualityPlayerViewController`), and it sits inside
/// `PlayerHostViewController`, which draws the skip pills above it and owns the transport bar's first appearance.
/// The transport UI, scrubbing, info panel and remote handling stay first-party; the app only supplies the
/// player and its own entries — the quality menu and the previous/next episode controls — through the
/// sanctioned `transportBarCustomMenuItems` hook.
struct PlayerViewController: UIViewControllerRepresentable {
    let player: AVPlayer
    /// Whether the viewer wants the television to follow the video's frame rate («Настройки»).
    let matchesDisplayFrameRate: Bool
    /// Every quality of the episode, best first.
    let qualities: [StreamQuality]
    let selectedQuality: StreamQuality
    let onSelectQuality: (StreamQuality) -> Void
    /// People credited on the release, drawn as the «Работа над релизом» tab of the info panel.
    let staff: [PlaybackInfo.Member]
    /// Whether the release has an episode on either side of this one.
    let canPlayPrevious: Bool
    /// Whether another episode follows this one.
    let canPlayNext: Bool
    /// Switches to the neighbouring episode without leaving the player.
    let onPlayPrevious: () -> Void
    let onPlayNext: () -> Void
    /// Position of the episode in the release, so the host knows when the player has moved on to another one.
    let episodeOrdinal: Int
    /// Hint to show, `nil` when it has to stay out of the way.
    let hint: PlayerModel.SkipHint?
    /// Acts on the primary pill: seek past the segment, or hand over to the next episode.
    let onHintSkip: () -> Void
    /// «Смотреть»: takes the offer away without skipping.
    let onHintWatch: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> PlayerHostViewController {
        let controller = PlayerHostViewController()
        let player = controller.player
        // The display criteria must have exactly one owner, and it is `DisplayMode`, not AVKit: AVKit
        // publishes the criteria of the asset it plays, but an AniLiberty playlist carries no FRAME-RATE, so
        // AVKit derives nothing and has never asked the television for anything. Our layer reads the video
        // track instead. Leaving AVKit's own matching on would mean two writers taking turns, and the screen
        // would switch twice — or flip back to its default mode the moment AVKit's empty answer landed.
        player.appliesPreferredDisplayCriteriaAutomatically = false
        player.matchesDisplayFrameRate = matchesDisplayFrameRate
        player.player = self.player
        player.view.backgroundColor = .black
        controller.episodeOrdinal = episodeOrdinal
        context.coordinator.updateOverlay(on: controller, from: self)
        context.coordinator.updateMenu(on: controller, from: self)
        context.coordinator.updateInfoTabs(on: controller, from: self)
        return controller
    }

    func updateUIViewController(_ controller: PlayerHostViewController, context: Context) {
        if controller.player.player !== player {
            controller.player.player = player
        }
        // The setting is read once per playback session; handing it over on every update keeps the controller
        // — which owns the live criteria — in step when the representable is rebuilt around it.
        controller.player.matchesDisplayFrameRate = matchesDisplayFrameRate
        // A new episode starts the way the first one did: no transport bar until the viewer asks for it.
        if controller.episodeOrdinal != episodeOrdinal {
            controller.episodeOrdinal = episodeOrdinal
            controller.hidePlaybackControlsForNewEpisode()
        }
        context.coordinator.updateOverlay(on: controller, from: self)
        context.coordinator.updateMenu(on: controller, from: self)
        context.coordinator.updateInfoTabs(on: controller, from: self)
    }

    /// Takes the display request back as the controller goes away, so the screen it returns to — «Главная» —
    /// is drawn in the mode the television's owner chose, not in the film's.
    static func dismantleUIViewController(
        _ controller: PlayerHostViewController,
        coordinator _: Coordinator
    ) {
        controller.player.clearDisplayMode()
    }

    @MainActor
    final class Coordinator {
        /// Credits the info tab was last built from, so the strip is left alone while an episode changes.
        private var appliedStaffSignature: String?

        /// The staff tab, kept alive between rebuilds of the bar.
        private var staffTab: UIViewController?

        /// Hands the host the offer the model wants, in the terms the pills are drawn from.
        func updateOverlay(on controller: PlayerHostViewController, from representable: PlayerViewController) {
            let offer = representable.hint.map { hint in
                PlayerHostViewController.SkipOffer(
                    title: Self.title(for: hint.action),
                    watchTitle: String(localized: "player.skip.watch"),
                    offersWatch: hint.offersWatch,
                    watchLeads: hint.watchLeads,
                    remaining: hint.remaining,
                    total: hint.total
                )
            }
            controller.apply(offer: offer, onSkip: representable.onHintSkip, onWatch: representable.onHintWatch)
        }

        private static func title(for action: PlayerModel.SkipAction) -> String {
            switch action {
            case let .skip(timecode):
                let key = timecode.kind == .opening ? "player.skip.opening" : "player.skip.ending"
                return String(localized: String.LocalizationValue(key))
            case .nextEpisode:
                return String(localized: "player.skip.nextEpisode")
            }
        }

        /// Hands the info panel its own tab, or removes it for a release without credits.
        ///
        /// The tab strip is built by the system from `customInfoViewControllers`; AVKit takes the tab's title
        /// from the controller and aligns every tab by the tallest one. The controller is rebuilt only when the
        /// credits change, so walking through episodes does not disturb the strip under the viewer.
        func updateInfoTabs(on controller: PlayerHostViewController, from representable: PlayerViewController) {
            let signature = representable.staff.map(\.id).joined(separator: ",")
            guard signature != appliedStaffSignature else { return }
            appliedStaffSignature = signature
            staffTab = PlayerStaffInfo.controller(for: representable.staff)
            controller.player.customInfoViewControllers = staffTab.map { [$0] } ?? []
        }

        func updateMenu(on controller: PlayerHostViewController, from representable: PlayerViewController) {
            controller.player.menuProvider = { Self.payload(from: representable) }
            controller.player.infoTabsProvider = { [weak self] in self?.staffTab.map { [$0] } ?? [] }
            controller.player.applyMenuItems()
        }

        /// One `UIMenu` with an action per stream, flanked by one `UIAction` per neighbouring episode.
        ///
        /// Two shapes of the same data behave differently here, and only this one is usable for the quality
        /// list: a list of flat `UIAction`s is drawn as unlabelled circles that the focus engine never reaches,
        /// while a single `UIMenu` becomes a real transport-bar button that opens the system popup
        /// (ADR 0016, superseding ADR 0014).
        ///
        /// The episode controls are plain `UIAction`s with an SF Symbol image and no title on screen: the bar
        /// draws them from the image alone, exactly like the system's own skip glyphs, and reads the title to
        /// VoiceOver. One press starts the neighbour — there is no popup to open, because there is nothing to
        /// choose between.
        private static func payload(
            from representable: PlayerViewController
        ) -> (items: [UIMenuElement], signature: String) {
            var items: [UIMenuElement] = []
            if representable.canPlayPrevious {
                items.append(
                    episodeAction(
                        title: String(localized: "player.previousEpisode"),
                        systemImage: "backward.end",
                        action: representable.onPlayPrevious
                    )
                )
            }
            if representable.canPlayNext {
                items.append(
                    episodeAction(
                        title: String(localized: "player.nextEpisode"),
                        systemImage: "forward.end",
                        action: representable.onPlayNext
                    )
                )
            }
            items.append(qualityMenu(from: representable))

            let signature = representable.qualities.map(\.rawValue).joined(separator: ",")
                + "@\(representable.selectedQuality.rawValue)"
                + "|previous:\(representable.canPlayPrevious)"
                + "|next:\(representable.canPlayNext)"
            return (items, signature)
        }

        /// A transport-bar button that starts the previous or next episode on one press.
        ///
        /// - Parameters:
        ///   - title: VoiceOver label; tvOS never draws it.
        ///   - systemImage: SF Symbol drawn in the bar — the system's own skip-to-previous/next glyph.
        ///   - action: Switch performed by the player.
        /// - Returns: The action, ready to be placed in `transportBarCustomMenuItems`.
        private static func episodeAction(
            title: String,
            systemImage: String,
            action: @escaping () -> Void
        ) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: systemImage)) { _ in
                action()
            }
        }

        /// The quality entry: one `UIMenu` whose image is the running quality.
        private static func qualityMenu(from representable: PlayerViewController) -> UIMenu {
            let actions = representable.qualities.map { quality in
                UIAction(
                    title: "\(quality.rawValue)p",
                    state: quality == representable.selectedQuality ? .on : .off
                ) { _ in
                    representable.onSelectQuality(quality)
                }
            }
            return UIMenu(
                title: String(localized: "player.quality.menu"),
                image: badge(for: representable.selectedQuality),
                children: actions
            )
        }

        /// The transport bar draws its entry from the image alone — the title only reaches VoiceOver —
        /// so the image *is* the label: the running quality, written out ("1080p"). A generic glyph
        /// told the viewer nothing.
        private static func badge(for quality: StreamQuality) -> UIImage {
            let text = "\(quality.rawValue)p" as NSString
            let font = UIFont.systemFont(ofSize: 27, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.white,
            ]
            let textSize = text.size(withAttributes: attributes)
            let size = CGSize(width: ceil(textSize.width) + 8, height: ceil(textSize.height))
            let format = UIGraphicsImageRendererFormat.preferred()
            format.opaque = false
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                text.draw(at: CGPoint(x: 4, y: 0), withAttributes: attributes)
            }
            return image.withRenderingMode(.alwaysOriginal)
        }
    }
}
