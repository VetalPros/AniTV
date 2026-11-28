import AniLibertyKit
import SwiftUI

/// The viewer's score as ten focusable stars, with the caption on their right.
///
/// This is the control the site has: each star is its own Select, Left/Right walk them, and while a
/// star holds focus the stars up to it are filled as a preview — exactly the site's hover. When focus
/// leaves the row the saved score is shown again. Selecting the star that already carries the score
/// removes the rating.
struct RatingStarsView: View {
    let account: ReleaseAccountModel
    var focus: FocusState<DetailHeroAction?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 24) {
                starRow
                Text(caption)
                    .font(DesignTokens.Typography.detailCaption)
                    .foregroundStyle(account.ratingScore == 0 ? Color.secondary : Color.white)
                    .accessibilityIdentifier("detail.ratingValue")
            }
            if let message = account.ratingMessage {
                DetailAccountMessageView(message: message, identifier: "detail.ratingMessage")
            }
        }
    }

    private var caption: LocalizedStringKey {
        account.ratingScore == 0
            ? "detail.rating.empty"
            : "detail.rating.value \(account.ratingScore)"
    }

    /// Score the row draws: the star under focus as a preview, otherwise the saved one.
    private var displayedScore: Int {
        if case let .ratingStar(score) = focus.wrappedValue {
            return score
        }
        return account.ratingScore
    }

    private var starRow: some View {
        HStack(spacing: Self.starSpacing) {
            ForEach(1 ... 10, id: \.self) { score in
                starButton(score)
            }
        }
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.ratingStars")
        .accessibilityValue(Text(verbatim: String(displayedScore)))
    }

    /// Side of one star's cell. The row's step is this plus ``starSpacing``; the system focus effect
    /// is off, so the cell is also what the focus engine and the accessibility tree see.
    private static let starSide: CGFloat = 46
    private static let starSpacing: CGFloat = 6

    /// Draws the label and nothing else: no system platter, no lift, no background.
    private struct StarButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.85 : 1)
        }
    }

    private func starButton(_ score: Int) -> some View {
        let isFilled = score <= displayedScore
        let isSelected = score <= account.ratingScore
        let isFocused = focus.wrappedValue == .ratingStar(score)
        return Button {
            account.selectRating(score)
        } label: {
            Image(systemName: isFilled ? "star.fill" : "star")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(isFilled ? Palette.accent : Color.white.opacity(0.35))
                .scaleEffect(isFocused ? 1.14 : 1)
                .frame(width: Self.starSide, height: Self.starSide)
                // The focus indicator is drawn here instead of by the system: a circle exactly the
                // size of the star's cell, so it can never cover a neighbour.
                .background {
                    Circle()
                        .fill(Color.white.opacity(isFocused ? 0.18 : 0))
                        .overlay {
                            Circle()
                                .strokeBorder(Color.white.opacity(isFocused ? 0.9 : 0), lineWidth: 1.5)
                        }
                        .frame(width: Self.starSide, height: Self.starSide)
                }
                .animation(DesignTokens.Motion.focus, value: isFocused)
        }
        .buttonStyle(StarButtonStyle())
        .focusEffectDisabled()
        .frame(width: Self.starSide, height: Self.starSide)
        .contentShape(Circle())
        .focused(focus, equals: .ratingStar(score))
        .disabled(!account.canRate)
        .opacity(account.canRate ? 1 : 0.45)
        .accessibilityLabel(Text("detail.rating.star \(score)"))
        .accessibilityHint(Text("detail.rating.star.hint"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("detail.ratingStar.\(score)")
    }
}
