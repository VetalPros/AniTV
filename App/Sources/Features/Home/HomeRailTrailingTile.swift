import AniLibertyKit
import SwiftUI

/// What the tile at the end of a rail does and what it says while focused.
struct HomeRailTrailingTile {
    /// Line the caption panel shows while the tile holds focus.
    let caption: LocalizedStringKey
    /// Accessibility identifier of the tile.
    let identifier: String
    let action: () -> Void
}

/// The tile that ends a rail and leaves it: an arrow in a poster's slot, so the rail keeps its rhythm. The words
/// are in the rail's caption panel (``HomeRail/infoArea``) and in the tile's accessibility label, not on it.
struct HomeRailTrailingTileView: View {
    let scale: PosterScale
    let identifier: String
    let label: LocalizedStringKey
    var onFocusChange: (Bool) -> Void
    let action: () -> Void

    @FocusState private var isFocused: Bool
    /// The platform's lift is a scale animation; Reduce Motion switches it off, so focus needs a static cue.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.09))
                .overlay {
                    RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                }
                .overlay {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .overlay {
                    focusRing
                }
                .aspectRatio(DesignTokens.posterAspectRatio, contentMode: .fit)
                .shadow(color: .black.opacity(0.55), radius: 12, y: 12)
                .hoverEffect(.lift, isEnabled: !reduceMotion)
        }
        .buttonStyle(PosterCardButtonStyle())
        .focused($isFocused)
        // Exactly the poster's box: a shorter tile would change the rail's height when it takes focus.
        .frame(
            width: scale.metrics.width,
            height: scale.metrics.width / DesignTokens.posterAspectRatio
        )
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
        .onChange(of: isFocused) { _, focused in
            onFocusChange(focused)
        }
    }

    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }
}
