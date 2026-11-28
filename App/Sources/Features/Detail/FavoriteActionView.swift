import SwiftUI

/// The favourite heart with the community counter to its right.
///
/// The number takes no colour of its own: like the collection label, it must follow `.glass` so focus
/// can invert it. The glyph cannot follow the style (it carries a state colour), so it goes through
/// `GlassGlyph.tint(active:isFocused:)` instead. Without a counter the label is just the icon — no
/// empty space is reserved for a number the API did not send.
struct FavoriteActionView: View {
    /// How many users added the release to their favourites, when the API reports it.
    let favoritesCount: Int?
    /// Whether this release is among the viewer's favourites; it fills the heart.
    let isFavorite: Bool
    var focus: FocusState<DetailHeroAction?>.Binding
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(
                        GlassGlyph.tint(active: isFavorite, isFocused: focus.wrappedValue == .favorite)
                    )
                    .frame(width: 44, height: 44)
                if let favoritesCount {
                    Text(verbatim: favoritesCount.formatted())
                        .font(.system(size: 22, weight: .medium))
                        .monospacedDigit()
                }
            }
        }
        .buttonStyle(.glass)
        .focused(focus, equals: .favorite)
        .accessibilityIdentifier("detail.favoriteButton")
        .accessibilityLabel(isFavorite ? Text("detail.favorite.remove") : Text("detail.favorite.add"))
        .accessibilityValue(accessibilityValue)
    }

    /// Community counter as the heart's accessibility value; empty when the API gave none.
    ///
    /// The key is pluralised in the string catalog, and the `Int` interpolation is grouped by the
    /// locale, so Russian reads «7 609 добавили в избранное» on a grouping locale.
    private var accessibilityValue: Text {
        guard let favoritesCount else {
            return Text(verbatim: "")
        }
        return Text("detail.favorite.count \(favoritesCount)")
    }
}
