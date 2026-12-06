import AniLibertyKit
import os
import UIKit

/// The skip pill: one system `prominentGlass` button whose leading image is the countdown ring.
///
/// Deliberately not SwiftUI: a `UIHostingController` inside the content overlay never gave the focus engine a
/// real focus item, so a control in it could not be reached with the remote. A `UIButton` is an ordinary focus
/// item: it takes focus when the offer appears and Select presses it.
///
/// There is one control only (the owner's decision of 2026-12-06): «Пропустить опенинг/эндинг» with its ring, or
/// «Следующая серия» when the credits ran out. The pill is the whole offer — no second «Смотреть» button and no
/// separate cancel action. The ring is laid out and tinted by the system exactly like the title, including the
/// label colour it resolves for the backdrop and the focus platter; the pill carries no colour of its own.
///
/// The view is built **complete** — title, ring, insets and glass — before it is put on screen: a button that
/// appears before its configuration has a 60×24 pt body, and a 24 pt tall glass rectangle is a small rounded
/// rectangle, not a capsule.
final class SkipHintOverlayView: UIView {
    /// Numbers of the pill, matching the rest of the player hint: 21 pt semibold, 10 pt vertical insets.
    private enum Metrics {
        static let titleSize: CGFloat = 21
        static let verticalInset: CGFloat = 10
        static let leadingInset: CGFloat = 8
        static let trailingInset: CGFloat = 8
        /// Diameter of the countdown ring inside the pill.
        static let ringSize: CGFloat = 32
        static let ringStroke: CGFloat = 3
        static let digitSize: CGFloat = 14
        /// Air between the ring and the title.
        static let ringGap: CGFloat = 8
    }

    let skipButton = SkipPillButton(name: "skip")

    var onSkip: (() -> Void)?

    /// Whole second last drawn inside the ring; the image is redrawn only when it changes.
    private var drawnSecond: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The offer is the only thing the viewer is being asked about, so focus stays on the pill.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [skipButton]
    }

    /// Applies the whole offer in one step: title, ring and insets in one configuration assignment, so the
    /// button never draws a body without them.
    ///
    /// - Parameters:
    ///   - title: Text of the pill («Пропустить опенинг», «Следующая серия»).
    ///   - countdown: Seconds left and total, `nil` when the offer does not count down.
    func configure(title: String, countdown: (remaining: TimeInterval, total: TimeInterval)?) {
        let second = countdown.map { max(0, Int($0.remaining.rounded(.up))) }
        drawnSecond = second
        let ring = countdown.map { value in
            let second = max(0, Int(value.remaining.rounded(.up)))
            return Self.ringImage(remaining: value.remaining, of: value.total, second: second)
        }
        skipButton.configuration = Self.pill(title: title, ring: ring)
        skipButton.accessibilityLabel = title
        // The number inside the ring is the one fact a UI test (and VoiceOver) can read from the pill without
        // guessing at pixels.
        skipButton.accessibilityValue = second.map(String.init)
    }

    /// Moves the ring on. Only the leading image changes, so the pill keeps its size and its pressed state.
    func updateCountdown(remaining: TimeInterval, total: TimeInterval) {
        let second = max(0, Int(remaining.rounded(.up)))
        guard second != drawnSecond else { return }
        drawnSecond = second
        skipButton.configuration?.image = Self.ringImage(remaining: remaining, of: total, second: second)
        skipButton.accessibilityValue = "\(second)"
    }

    /// One pill, configured from scratch: style, title, insets and the ring in the same assignment.
    private static func pill(title: String, ring: UIImage?) -> UIButton.Configuration {
        var configuration: UIButton.Configuration = .prominentGlass()
        var attributes = AttributeContainer()
        attributes.font = UIFont.systemFont(ofSize: Metrics.titleSize, weight: .semibold)
        configuration.attributedTitle = AttributedString(title, attributes: attributes)
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: Metrics.verticalInset,
            leading: Metrics.leadingInset,
            bottom: Metrics.verticalInset,
            trailing: Metrics.trailingInset
        )
        configuration.imagePlacement = .leading
        configuration.imagePadding = ring == nil ? 0 : Metrics.ringGap
        configuration.image = ring
        return configuration
    }

    /// Redraws the ring as a template image: one shape, one colour source, whatever the backdrop.
    private static func ringImage(remaining: TimeInterval, of total: TimeInterval, second: Int) -> UIImage {
        let size = CGSize(width: Metrics.ringSize, height: Metrics.ringSize)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let inset = Metrics.ringStroke / 2
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            let track = UIBezierPath(ovalIn: rect)
            track.lineWidth = Metrics.ringStroke
            UIColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()

            let share = total > 0 ? min(max(remaining / total, 0), 1) : 0
            guard share > 0 else { return }
            let arc = UIBezierPath(
                arcCenter: CGPoint(x: size.width / 2, y: size.height / 2),
                radius: rect.width / 2,
                startAngle: -.pi / 2,
                endAngle: -.pi / 2 + 2 * .pi * share,
                clockwise: true
            )
            arc.lineWidth = Metrics.ringStroke
            arc.lineCapStyle = .round
            UIColor.black.setStroke()
            arc.stroke()

            let text = "\(second)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: Metrics.digitSize, weight: .semibold),
                .foregroundColor: UIColor.black,
            ]
            let textSize = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2),
                withAttributes: attributes
            )
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private func setUp() {
        skipButton.translatesAutoresizingMaskIntoConstraints = false
        skipButton.configuration = .prominentGlass()
        skipButton.accessibilityIdentifier = "player.skipButton"
        skipButton.addTarget(self, action: #selector(skipTapped), for: .primaryActionTriggered)
        addSubview(skipButton)

        NSLayoutConstraint.activate([
            skipButton.topAnchor.constraint(equalTo: topAnchor),
            skipButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            skipButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            skipButton.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @objc private func skipTapped() {
        onSkip?()
    }
}

/// A pill that says, in the log, what the remote and the focus engine did to it.
///
/// Only the log can answer whether a press reaches the pill or is answered by the player: two lines in Console,
/// filtered by category `PlayerFocus`, say which. Kept after the single-pill change because the collapsed
/// transport bar depends on the same chain.
final class SkipPillButton: UIButton {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "PlayerFocus")

    let name: String

    init(name: String) {
        self.name = name
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func didUpdateFocus(
        in context: UIFocusUpdateContext,
        with coordinator: UIFocusAnimationCoordinator
    ) {
        super.didUpdateFocus(in: context, with: coordinator)
        let next = (context.nextFocusedView as? SkipPillButton)?.name ?? Self.describe(context.nextFocusedView)
        let previous = (context.previouslyFocusedView as? SkipPillButton)?.name ?? Self
            .describe(context.previouslyFocusedView)
        Self.logger
            .info(
                "Pill \(self.name, privacy: .public) focus next=\(next, privacy: .public) previous=\(previous, privacy: .public)"
            )
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            Self.logger
                .info("Pill \(self.name, privacy: .public) pressesBegan type=\(press.type.rawValue, privacy: .public)")
        }
        super.pressesBegan(presses, with: event)
    }

    private static func describe(_ view: UIView?) -> String {
        guard let view else { return "nil" }
        return String(describing: type(of: view))
    }
}
