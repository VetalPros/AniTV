import AniLibertyKit
import Foundation
import SwiftUI

/// The «Коллекции» block: six community counters (`added_in_*`), one tile each.
///
/// These numbers describe other viewers — how many planned, are watching, finished, postponed, dropped
/// the release and how many put it in their favourites. The viewer's own status is a different thing and
/// lives in the hero's collection button. No tile opens anything, but each one takes focus: the block
/// sits under the related rail and would otherwise be unreachable with the remote.
struct CollectionsSection: View {
    let release: Release

    /// Gap between the tiles: the focus lift grows a tile by about 7.7 %, and the old 20 pt let the focused
    /// tile touch its neighbours.
    private static let spacing: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("detail.collections.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
                .accessibilityIdentifier("detail.collectionsTitle")
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(tiles) { tile in
                    CollectionsTile(
                        value: tile.value,
                        title: tile.title,
                        identifier: "detail.collectionTile.\(tile.id)"
                    )
                }
            }
        }
        .focusSection()
    }

    /// One tile per counter, in the order the collections are listed everywhere else in the app.
    private var tiles: [Tile] {
        [
            Tile(id: "planned", title: "detail.collections.planned", value: release.plannedCollectionCount),
            Tile(id: "watching", title: "detail.collections.watching", value: release.watchingCollectionCount),
            Tile(id: "watched", title: "detail.collections.watched", value: release.watchedCollectionCount),
            Tile(id: "postponed", title: "detail.collections.postponed", value: release.postponedCollectionCount),
            Tile(id: "abandoned", title: "detail.collections.abandoned", value: release.abandonedCollectionCount),
            Tile(id: "favorites", title: "detail.collections.favorites", value: release.favoritesCount),
        ]
    }

    private struct Tile: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let value: Int?
    }
}

/// One counter: the number large, its collection name underneath.
///
/// The tile is a focus stop even though nothing opens from it. On tvOS a `ScrollView` only scrolls for
/// the focus, so a block under the last focusable element could never be brought on screen; making the
/// tiles focusable is what keeps this block reachable with the remote.
private struct CollectionsTile: View {
    let value: Int?
    let title: LocalizedStringKey
    let identifier: String

    @FocusState private var isFocused: Bool
    /// Reduce Motion switches the platform's lift off, so focus falls back to a drawn ring.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        tile
            .hoverEffect(.lift, isEnabled: !reduceMotion)
            .focusable()
            .focused($isFocused)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: valueText)
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(DesignTokens.Typography.cardMeta)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous))
        .overlay { focusRing }
    }

    /// Static focus cue for Reduce Motion, where the platform effect is switched off.
    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }

    /// Grouped digits, so «7609» reads as «7 609»; an em dash when the payload had no counter at all.
    ///
    /// Grouping is forced (`minimumGroupingDigits = 1`) because the locales this app runs in — Russian
    /// among them — follow CLDR and leave a four-digit number unseparated, while the block exists to make
    /// a big number readable at ten-foot distance.
    @MainActor
    private var valueText: String {
        guard let value else { return "—" }
        return CollectionCountFormat.grouped(value)
    }
}

/// Decimal formatter shared by the six tiles: grouped, without fractions, in the viewer's locale.
@MainActor
private enum CollectionCountFormat {
    static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 0
        // Some locales (Russian among them) follow CLDR and leave a four-digit number unseparated;
        // this block exists to make a big number readable, so the separator is forced.
        formatter.minimumGroupingDigits = 1
        return formatter
    }()

    static func grouped(_ value: Int) -> String {
        formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
