import AniLibertyKit
import os
import UIKit

/// The skip pills: always the same row of two system glass buttons, in the order the offer asks for.
///
/// Deliberately not SwiftUI: a `UIHostingController` never gave the focus engine a real focus item, so a
/// control in it could not be reached with the remote. `UIButton`s are ordinary focus items: Left/Right walks
/// between the two pills and Select presses the focused one.
///
/// The primary pill is one system `prominentGlass` button whose leading image is the countdown ring, so the
/// ring is laid out and tinted by the system exactly like the title — including the label colour it resolves
/// for the backdrop and the focus platter. The second pill is a plain `glass` button. Neither carries a colour
/// or a gradient of its own.
///
/// The view is built **complete** — order, both titles, the ring — before it is put on screen: a button that
/// appears before its configuration has a 60×24 pt body, and a 24 pt tall glass rectangle is a small rounded
/// rectangle, not a capsule. The owner saw exactly that for the first second of every offer.
final class SkipHintOverlayView: UIView {
    /// Numbers of the pill, matching the rest of the player hint: 21 pt semibold, 10 pt vertical insets.
    private enum Metrics {
        static let titleSize: CGFloat = 21
        static let verticalInset: CGFloat = 10
        static let leadingInset: CGFloat = 8
        static let trailingInset: CGFloat = 8
        /// Diameter of the countdown ring inside the primary pill.
        static let ringSize: CGFloat = 32
        static let ringStroke: CGFloat = 3
        static let digitSize: CGFloat = 14
        /// Air between the ring and the title.
        static let ringGap: CGFloat = 8
        /// Space between the two pills.
        static let spacing: CGFloat = 16
    }

    private let stack = UIStackView()
    let skipButton = SkipPillButton(name: "skip")
    let watchButton = SkipPillButton(name: "watch")

    var onSkip: (() -> Void)?
    var onWatch: (() -> Void)?

    /// The pill on the left. It is where focus lands when the offer appears, and it is the only pill there is
    /// when the offer has no «Смотреть».
    private(set) var leadingButton: SkipPillButton?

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

    /// Focus starts on the leading pill and stays inside the row: the offer is the only thing the viewer is
    /// being asked about, and a directional press that cannot move within it belongs to the player.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        leadingButton.map { [$0] } ?? []
    }

    /// Applies the whole offer in one step.
    ///
    /// - Parameters:
    ///   - title: Text of the skip pill («Пропустить опенинг», «Следующая серия»).
    ///   - watchTitle: Text of the second pill.
    ///   - offersWatch: Whether «Смотреть» is part of the offer.
    ///   - watchLeads: Whether «Смотреть» is the pill on the left, which is also the one that takes focus.
    ///   - countdown: Seconds left and total, `nil` when the offer does not count down.
    func configure(
        title: String,
        watchTitle: String,
        offersWatch: Bool,
        watchLeads: Bool,
        countdown: (remaining: TimeInterval, total: TimeInterval)?
    ) {
        let order: [SkipPillButton] = offersWatch && watchLeads
            ? [watchButton, skipButton]
            : [skipButton, watchButton]
        arrange(order: order, offersWatch: offersWatch)
        leadingButton = order[0]

        let second = countdown.map { max(0, Int($0.remaining.rounded(.up))) }
        drawnSecond = second
        var ring: UIImage?
        if let countdown, let second {
            ring = Self.ringImage(remaining: countdown.remaining, of: countdown.total, second: second)
        }
        skipButton.configuration = pill(style: .prominent, title: title, ring: ring)
        watchButton.configuration = pill(style: .plain, title: watchTitle, ring: nil)
        skipButton.accessibilityLabel = title
        watchButton.accessibilityLabel = watchTitle
        skipButton.accessibilityValue = second.map(String.init)
    }

    /// Moves the ring on. Only the leading image changes, so the pill keeps its size and its pressed state.
    func updateCountdown(remaining: TimeInterval, total: TimeInterval) {
        let second = max(0, Int(remaining.rounded(.up)))
        guard second != drawnSecond else { return }
        drawnSecond = second
        skipButton.configuration?.image = Self.ringImage(remaining: remaining, of: total, second: second)
        // The number inside the ring is the one fact a UI test (and VoiceOver) can read from the pill without
        // guessing at pixels.
        skipButton.accessibilityValue = "\(second)"
    }

    /// One pill, configured from scratch: style, title, insets and the ring all in the same assignment, so the
    /// button never draws a body without them.
    private func pill(
        style: PillStyle,
        title: String,
        ring: UIImage?
    ) -> UIButton.Configuration {
        var configuration: UIButton.Configuration = switch style {
        case .prominent: .prominentGlass()
        case .plain: .glass()
        }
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

    private enum PillStyle {
        case prominent
        case plain
    }

    /// Puts the pills in reading order, which is also the order the focus engine walks.
    private func arrange(order: [SkipPillButton], offersWatch: Bool) {
        for (index, button) in order.enumerated() {
            if button.superview !== stack {
                stack.addArrangedSubview(button)
            }
            stack.insertArrangedSubview(button, at: index)
        }
        watchButton.isHidden = !offersWatch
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
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Metrics.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        skipButton.accessibilityIdentifier = "player.skipButton"
        watchButton.accessibilityIdentifier = "player.watchButton"
        skipButton.addTarget(self, action: #selector(skipTapped), for: .primaryActionTriggered)
        watchButton.addTarget(self, action: #selector(watchTapped), for: .primaryActionTriggered)

        stack.addArrangedSubview(skipButton)
        stack.addArrangedSubview(watchButton)
        leadingButton = skipButton

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @objc private func skipTapped() {
        onSkip?()
    }

    @objc private func watchTapped() {
        onWatch?()
    }
}

/// A pill that says, in the log, what the remote and the focus engine did to it.
///
/// The owner reported that focus enters the overlay and Select works, but Right never reaches the second pill
/// on the television. That is a routing question, not a layout one, and only the log can answer it: the press
/// either reaches this button (the focus engine kept it), or it is answered by the player. Two lines in
/// Console, filtered by category `PlayerFocus`, say which.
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
