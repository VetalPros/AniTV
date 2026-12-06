import AniLibertyKit
import AVKit
import SwiftUI
import UIKit

/// Thin SwiftUI wrapper around the system `AVPlayerViewController`.
///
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
    /// Hint to show, `nil` when it has to stay out of the way.
    let hint: PlayerModel.SkipHint?
    /// Acts on the primary pill: seek past the segment, or hand over to the next episode.
    let onHintSkip: () -> Void
    /// «Смотреть»: takes the offer away without skipping.
    let onHintWatch: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> QualityPlayerViewController {
        let controller = QualityPlayerViewController()
        // The display criteria must have exactly one owner, and it is `DisplayMode`, not AVKit: AVKit
        // publishes the criteria of the asset it plays, but an AniLiberty playlist carries no FRAME-RATE, so
        // AVKit derives nothing and has never asked the television for anything. Our layer reads the video
        // track instead. Leaving AVKit's own matching on would mean two writers taking turns, and the screen
        // would switch twice — or flip back to its default mode the moment AVKit's empty answer landed.
        controller.appliesPreferredDisplayCriteriaAutomatically = false
        controller.matchesDisplayFrameRate = matchesDisplayFrameRate
        controller.player = player
        controller.showsPlaybackControls = true
        controller.view.backgroundColor = .black
        context.coordinator.installOverlay(on: controller, from: self)
        context.coordinator.updateMenu(on: controller, from: self)
        context.coordinator.updateInfoTabs(on: controller, from: self)
        return controller
    }

    func updateUIViewController(_ controller: QualityPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
        // The setting is read once per playback session; handing it over on every update keeps the controller
        // — which owns the live criteria — in step when the representable is rebuilt around it.
        controller.matchesDisplayFrameRate = matchesDisplayFrameRate
        context.coordinator.updateOverlay(on: controller, from: self)
        context.coordinator.updateMenu(on: controller, from: self)
        context.coordinator.updateInfoTabs(on: controller, from: self)
    }

    /// Takes the display request back as the controller goes away, so the screen it returns to — «Главная» —
    /// is drawn in the mode the television's owner chose, not in the film's.
    static func dismantleUIViewController(
        _ controller: QualityPlayerViewController,
        coordinator _: Coordinator
    ) {
        controller.clearDisplayMode()
    }

    @MainActor
    final class Coordinator {
        /// The skip hint, built in UIKit inside the player's content overlay.
        private var overlay: SkipHintOverlayView?
        /// Trailing inset of the hint.
        private static let overlayInset: CGFloat = 120
        /// Credits the info tab was last built from, so the strip is left alone while an episode changes.
        private var appliedStaffSignature: String?

        /// The staff tab, kept alive between rebuilds of the bar.
        private var staffTab: UIViewController?
        /// How far the hint sits above the bottom edge.
        ///
        /// The transport bar is drawn over the bottom ~200 pt of the screen (scrubber, elapsed time, the
        /// quality and audio chips), so the hint lives above that band instead of hiding whenever the bar is
        /// open: there is no public callback for the bar, and hiding on focus made the control disappear while
        /// the viewer was moving to it.
        private static let overlayBottomInset: CGFloat = 300

        func installOverlay(on controller: QualityPlayerViewController, from representable: PlayerViewController) {
            guard let contentOverlay = controller.contentOverlayView else { return }
            let overlay = SkipHintOverlayView()
            overlay.translatesAutoresizingMaskIntoConstraints = false
            overlay.onSkip = representable.onHintSkip
            overlay.onWatch = representable.onHintWatch
            contentOverlay.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.trailingAnchor.constraint(
                    equalTo: contentOverlay.trailingAnchor,
                    constant: -Self.overlayInset
                ),
                overlay.bottomAnchor.constraint(
                    equalTo: contentOverlay.bottomAnchor,
                    constant: -Self.overlayBottomInset
                ),
                overlay.leadingAnchor.constraint(
                    greaterThanOrEqualTo: contentOverlay.leadingAnchor,
                    constant: Self.overlayInset
                ),
            ])
            controller.overlayView = overlay
            self.overlay = overlay
            updateOverlay(on: controller, from: representable)
        }

        func updateOverlay(on controller: QualityPlayerViewController, from representable: PlayerViewController) {
            guard let overlay else { return }
            overlay.onSkip = representable.onHintSkip
            overlay.onWatch = representable.onHintWatch
            controller.hintIsWanted = representable.hint != nil
            if let hint = representable.hint {
                overlay.configure(
                    title: Self.title(for: hint.action),
                    offersWatch: hint.offersWatch,
                    watchTitle: String(localized: "player.skip.watch"),
                    countdown: hint.remaining.flatMap { remaining in
                        hint.total.map { (remaining: remaining, total: $0) }
                    }
                )
            }
            // The controller decides whether the hint may be on screen: it also has to hide it while the
            // television switches its display mode, when the picture is black (see `syncOverlayVisibility`).
            controller.syncOverlayVisibility()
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
        func updateInfoTabs(on controller: QualityPlayerViewController, from representable: PlayerViewController) {
            let signature = representable.staff.map(\.id).joined(separator: ",")
            guard signature != appliedStaffSignature else { return }
            appliedStaffSignature = signature
            staffTab = PlayerStaffInfo.controller(for: representable.staff)
            controller.customInfoViewControllers = staffTab.map { [$0] } ?? []
        }

        func updateMenu(on controller: QualityPlayerViewController, from representable: PlayerViewController) {
            controller.menuProvider = { Self.payload(from: representable) }
            controller.infoTabsProvider = { [weak self] in self?.staffTab.map { [$0] } ?? [] }
            controller.applyMenuItems()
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
