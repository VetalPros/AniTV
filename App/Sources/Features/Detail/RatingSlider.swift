import SwiftUI

/// Score control of the release detail screen: one focus stop that walks `0...10` with Left/Right,
/// drawn as a bar with a knob and paired with a separate read-only star indicator by the hero.
///
/// SwiftUI's `Slider` and UIKit's `UISlider` are both unavailable on tvOS, so the system control the
/// task asks for does not exist on this platform. This is the same interaction in a custom view: one
/// focusable bar, Left/Right one point per press, no Select action, and an accessibility adjustable
/// action for VoiceOver. The star row underneath stays an indicator, never a set of ten buttons.
struct RatingSlider: View {
    /// Current score, `0` for «not rated».
    let value: Int
    /// `false` while signed out: the bar is dimmed and does not take focus.
    let isEnabled: Bool
    /// The hero's focus state, shared so Up can hand focus back to the action row.
    var focus: FocusState<DetailHeroAction?>.Binding
    /// Control that owns focus when the viewer presses Up: the first action of the hero.
    let upTarget: DetailHeroAction
    /// Called with `-1` or `+1` after every Left/Right press.
    let onStep: (Int) -> Void

    private static let trackWidth: CGFloat = 498
    private static let knobSize: CGFloat = 22
    private static let controlWidth: CGFloat = trackWidth + knobSize
    private static let controlHeight: CGFloat = 44

    /// Whether the bar itself holds focus.
    private var isFocused: Bool {
        focus.wrappedValue == .ratingSlider
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: Self.trackWidth, height: 8)
                .offset(x: Self.knobSize / 2)
            Capsule()
                .fill(Palette.accent)
                .frame(width: max(fillWidth, 0), height: 8)
                .offset(x: Self.knobSize / 2)
            Circle()
                .fill(Color.white)
                .frame(width: Self.knobSize, height: Self.knobSize)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .offset(x: fillWidth)
        }
        .frame(width: Self.controlWidth, height: Self.controlHeight)
        .background {
            Capsule()
                .fill(Color.white.opacity(isFocused ? 0.12 : 0))
        }
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(isFocused ? 0.9 : 0), lineWidth: 2)
        }
        .animation(DesignTokens.Motion.focus, value: isFocused)
        .contentShape(Capsule())
        .focusable(isEnabled)
        .focused(focus, equals: .ratingSlider)
        .onMoveCommand(perform: move)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("detail.rating.title"))
        .accessibilityValue(Text(verbatim: String(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onStep(1)
            case .decrement: onStep(-1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("detail.ratingSlider")
    }

    /// Length of the accent fill; at `0` it collapses, at `10` it reaches the end of the track.
    private var fillWidth: CGFloat {
        Self.trackWidth * CGFloat(min(max(value, 0), 10)) / 10
    }

    private func move(_ direction: MoveCommandDirection) {
        guard isEnabled else { return }
        switch direction {
        case .left:
            onStep(-1)
        case .right:
            onStep(1)
        case .up:
            // Nothing sits above the bar, and a focusable view with no neighbour keeps focus on Up.
            // Handing it back to the action row is what makes the hero exit predictable.
            focus.wrappedValue = upTarget
        default:
            break
        }
    }
}
