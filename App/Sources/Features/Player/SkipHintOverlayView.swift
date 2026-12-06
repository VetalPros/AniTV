import AniLibertyKit
import UIKit

/// The skip pills, built in UIKit inside `AVPlayerViewController.contentOverlayView`.
///
/// Deliberately not SwiftUI: a `UIHostingController` inside the content overlay never gave the focus engine a
/// real focus item, so a control in it could not be reached with the remote. `UIButton`s are ordinary focus
/// items: Left/Right walks between the two pills and Select presses the focused one, which is what makes
/// «Смотреть» usable. The proof lives in `PlayerSkipUITests.testBothPillsTakeFocusAndSelectActsOnWatch`.
///
/// The primary pill is one system `prominentGlass` button whose leading image is the countdown ring, so the
/// ring is laid out and tinted by the system exactly like the title — including the label colour it resolves
/// for the backdrop and the focus platter. The second pill is a plain `glass` button. Neither carries a colour
/// or a gradient of its own.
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
    let skipButton = UIButton(type: .system)
    let watchButton = UIButton(type: .system)

    var onSkip: (() -> Void)?
    var onWatch: (() -> Void)?

    /// What the buttons were last configured with, so a countdown tick does not rebuild them.
    private var appliedSkipTitle: String?
    private var appliedWatchTitle: String?
    private var showsRing = false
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

    /// Applies what the overlay should offer.
    ///
    /// - Parameters:
    ///   - title: Text of the primary control («Пропустить опенинг», «Следующая серия»).
    ///   - offersWatch: Whether the second pill «Смотреть» is part of the offer.
    ///   - watchTitle: Text of the second pill.
    ///   - countdown: Seconds left and total, `nil` when the offer does not count down.
    func configure(
        title: String,
        offersWatch: Bool,
        watchTitle: String,
        countdown: (remaining: TimeInterval, total: TimeInterval)?
    ) {
        let ringIsWanted = countdown != nil
        if title != appliedSkipTitle || ringIsWanted != showsRing {
            appliedSkipTitle = title
            showsRing = ringIsWanted
            drawnSecond = nil
            apply(title: title, to: skipButton, showsRing: ringIsWanted)
        }
        if offersWatch, watchTitle != appliedWatchTitle {
            appliedWatchTitle = watchTitle
            apply(title: watchTitle, to: watchButton, showsRing: false)
        }
        if watchButton.isHidden == offersWatch {
            watchButton.isHidden = !offersWatch
        }
        if let countdown {
            drawCountdown(countdown.remaining, of: countdown.total)
        }
        // The number inside the ring is the one fact a UI test (and VoiceOver) can read from the pill without
        // guessing at pixels.
        skipButton.accessibilityValue = countdown.map { "\(max(0, Int($0.remaining.rounded(.up))))" }
    }

    private func apply(title: String, to button: UIButton, showsRing: Bool) {
        guard var configuration = button.configuration else { return }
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
        configuration.imagePadding = showsRing ? Metrics.ringGap : 0
        if !showsRing {
            configuration.image = nil
        }
        button.configuration = configuration
        button.accessibilityLabel = title
    }

    /// Redraws the ring once per whole second, which is as often as the number in it changes.
    ///
    /// The image is a template, so the button style tints it with the same label colour it gives the title —
    /// one shape, one colour source, whatever the backdrop.
    private func drawCountdown(_ remaining: TimeInterval, of total: TimeInterval) {
        let second = max(0, Int(remaining.rounded(.up)))
        guard second != drawnSecond else { return }
        drawnSecond = second
        skipButton.configuration?.image = Self.ringImage(remaining: remaining, total: total, second: second)
    }

    private static func ringImage(remaining: TimeInterval, total: TimeInterval, second: Int) -> UIImage {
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

        skipButton.configuration = .prominentGlass()
        watchButton.configuration = .glass()

        skipButton.accessibilityIdentifier = "player.skipButton"
        watchButton.accessibilityIdentifier = "player.watchButton"
        skipButton.addTarget(self, action: #selector(skipTapped), for: .primaryActionTriggered)
        watchButton.addTarget(self, action: #selector(watchTapped), for: .primaryActionTriggered)

        stack.addArrangedSubview(skipButton)
        stack.addArrangedSubview(watchButton)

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
