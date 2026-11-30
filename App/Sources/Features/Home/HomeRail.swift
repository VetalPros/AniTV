import AniLibertyKit
import SwiftUI

/// One horizontal rail on «Главная» or «Расписание»: a single-line title, captionless posters the remote walks
/// left to right (ADR 0031), and one caption panel below the rail that follows that focus.
///
/// A tile is as wide as the viewer chose in «Настройки» (``PosterScale``: 244 pt at 100 %, 366 pt at 150 %) with
/// the 48 pt rail gap. At the 130 % default (317 pt) four full posters fit the width the shell leaves, and the
/// fifth starts before the right edge, so the rail still reads as scrollable. The gap is wide on purpose: the
/// platform's lift grows a focused tile by ~7.7 %, so a focused poster keeps air to both neighbours instead of
/// covering them.
///
/// The top of the carousel carries 28 pt, four times the bottom's 8 pt: a focused tile at 150 % grows ~20 pt
/// upwards, so this is what keeps its top edge clear of the rail title above it.
///
/// The rail no longer repeats a caption under every poster. ``RailInfoPanel`` shows the title and metadata of
/// the card holding focus (the first card until the rail is focused), so the posters get the whole visual field
/// and the text is read once. The rail also warms the release details of the cards in and around the visible
/// window, so the panel's «Серии» piece is ready when focus lands. A rail that pages
/// (``LatestReleasesViewModel``) also reports the focused index, which is how the model knows the viewer is
/// close enough to the end to fetch the next page.
struct HomeRail: View {
    let title: LocalizedStringKey
    let releases: [Release]
    /// How large the viewer wants the posters on this rail.
    let scale: PosterScale
    /// Accessibility identifier of a card, so a test can tell the rails apart.
    let cardIdentifier: String
    /// Accessibility identifier of the rail itself.
    let railIdentifier: String
    /// Session cache behind the panel's «Серии» piece.
    let episodeRanges: EpisodeRangeStore
    /// Accessibility identifier of the panel's hidden text probe, when the rail has one.
    var infoProbeIdentifier: String?
    /// Invisible freshness marker, present only when a UI test asked for one (see ``RefreshProbe``).
    var refreshProbe: RefreshProbeStamp?
    /// Invisible loaded-card counter, present only when a UI test asked for one (see ``HomeProbe``).
    var loadedCountProbe: HomeProbeStamp?
    var takesDefaultFocus = false
    let onSelect: (Release) -> Void
    /// Tells a paging rail which card just took focus. Rails that load in one go ignore it.
    var onFocusIndexChange: ((Int) -> Void)?
    /// A door after the last card, when the rail's end is a way into another screen (see ``HomeRailTrailingTile``).
    var trailingTile: HomeRailTrailingTile?

    /// The card whose caption is on display. `nil` until the first card appears, and again if the list is
    /// replaced without it; the panel then falls back to the first card.
    @State private var focusedID: Int?
    /// Whether the trailing tile, not a poster, holds focus. The panel then shows the tile's own words.
    @State private var trailingIsFocused = false
    /// Which poster holds focus, at the rail's level rather than each card's own: this is what lets a Menu
    /// press put focus back on the first card, including on a card the lazy stack has not built yet.
    @FocusState private var focusedCard: Int?
    /// Bumped by ``returnToStart()``. It identifies the horizontal strip, and a new identity is a strip whose
    /// content starts at the leading edge again — the only way back to a poster the lazy stack has thrown away.
    @State private var stripGeneration = 0
    /// Reduce Motion turns the return into an instant rebuild, as it does everywhere else in the app.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long the rebuilt strip takes to slide in and out. Deliberately **not** derived from the distance the
    /// viewer walked: the strip is replaced rather than scrolled, so the return costs the same 0.24 s from the
    /// second card as from the sixtieth, which is the owner's requirement (ADR 0052).
    private static let returnTransitionDuration: Double = 0.24
    /// Sideways travel of the transition, in points. The old strip leaves to the right and the new one arrives
    /// from the left, so the movement reads as «back» without being a flight across dozens of posters.
    private static let returnSlideOffset: CGFloat = 80

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            rail
            infoArea
        }
        .onChange(of: releases) { _, releases in
            // A refreshed list that no longer holds the focused release must not leave a stranger's caption
            // under the rail; the panel falls back to the first card.
            if let focusedID, !releases.contains(where: { $0.id == focusedID }) {
                self.focusedID = nil
            }
            prefetchWindow(around: focusedIndex(in: releases), ahead: initialPrefetchAhead)
        }
        // The caption panel's «Серии» piece is a detail request; the rail warms the cards a viewer can reach
        // before the focus lands on them, so the panel does not visibly fill itself in.
        .onAppear {
            prefetchWindow(around: focusedIndex(in: releases), ahead: initialPrefetchAhead)
        }
        .onChange(of: focusedID) { _, id in
            guard let id, let index = releases.firstIndex(where: { $0.id == id }) else { return }
            prefetchWindow(around: index, ahead: focusedPrefetchAhead)
        }
        .onDisappear {
            let store = episodeRanges
            let tag = railIdentifier
            Task { await store.cancelPrefetch(tag: tag) }
        }
        // The probes sit in the header's corner rather than in the stack: they must not add a single point of
        // height to a header whose whole purpose is to be compact.
        .overlay(alignment: .topLeading) {
            refreshProbe
        }
        .overlay(alignment: .topLeading) {
            loadedCountProbe
        }
    }

    // MARK: Rail

    /// The horizontal strip. Its identity changes when Back has to bring the viewer home: `ScrollViewReader`
    /// cannot scroll to a poster the lazy stack has already torn down, and a focus state can only name a view
    /// that exists, so a new strip — one which starts at its leading edge with poster 0 built — is both the
    /// scroll and the thing the focus engine needs. A `ScrollViewReader` around it would promise something it
    /// cannot deliver on the far cards, so there is none.
    ///
    /// The identity change carries an asymmetric transition: the outgoing strip slides right and fades out, the
    /// incoming one slides in from the left and fades in. It is the same short animation whatever the distance,
    /// because nothing travels across the cards — only the strip's identity changes.
    private var rail: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: DesignTokens.railSpacing) {
                ForEach(Array(releases.enumerated()), id: \.element.id) { index, release in
                    posterCard(release: release, index: index)
                        .frame(width: scale.metrics.width)
                        // The identity is pinned to the position, not to the release: the feed only ever
                        // appends a page, so a position keeps its card for the whole life of the rail.
                        .id(index)
                }

                if let trailingTile {
                    trailingTileView(trailingTile)
                }
            }
            .padding(.horizontal, DesignTokens.screenInset)
            // Asymmetric on purpose: the platform's lift grows a focused poster upwards as well as
            // sideways, and the bottom only has to keep the caption panel off the artwork.
            .padding(.top, 28)
            .padding(.bottom, 8)
        }
        .scrollClipDisabled()
        .accessibilityIdentifier(railIdentifier)
        .id(stripGeneration)
        .transition(
            .asymmetric(
                insertion: .offset(x: -Self.returnSlideOffset).combined(with: .opacity),
                removal: .offset(x: Self.returnSlideOffset).combined(with: .opacity)
            )
        )
    }

    /// One poster. Every card except the first answers Menu by going back to the start of the rail; the first
    /// card deliberately has no handler, otherwise Menu would be swallowed here and «Главная» could never be
    /// left (or «Расписание», which draws the same rail). Focus enters a rail on its first card, so the
    /// platform keeps its own Menu behaviour exactly where the viewer needs it.
    @ViewBuilder
    private func posterCard(release: Release, index: Int) -> some View {
        let card = PosterCard(
            release: release,
            style: .rail(scale),
            takesDefaultFocus: takesDefaultFocus && index == 0,
            identifier: cardIdentifier,
            showsCaption: false,
            onFocusChange: { focused in
                guard focused else { return }
                trailingIsFocused = false
                focusedID = release.id
                onFocusIndexChange?(index)
            },
            focus: FocusInput(binding: $focusedCard, value: index),
            action: {
                onSelect(release)
            }
        )
        if index == 0 {
            card
        } else {
            card.onExitCommand { returnToStart() }
        }
    }

    /// The arrow that ends the rail. It sits last, so it is never the first card: Back on it goes to the start
    /// of the rail as well.
    @ViewBuilder
    private func trailingTileView(_ tile: HomeRailTrailingTile) -> some View {
        let view = HomeRailTrailingTileView(
            scale: scale,
            identifier: tile.identifier,
            label: tile.caption,
            onFocusChange: { focused in trailingIsFocused = focused },
            action: tile.action
        )
        if releases.isEmpty {
            // Nothing to go back to: leaving Menu alone is the honest behaviour for a rail with no cards.
            view
        } else {
            view.onExitCommand { returnToStart() }
        }
    }

    /// Sends the rail back to its first poster: a fresh strip starting at the leading edge, then focus.
    private func returnToStart() {
        guard let first = releases.first else { return }
        // The panel is set here as well as in the card's focus callback. After a jump from the far end the
        // first card appears already focused, so its `onChange` would report nothing and the panel would keep
        // the caption of the card we just left.
        focusedID = first.id
        trailingIsFocused = false
        // The focus state is cleared before the strip is rebuilt: the reassignment afterwards has to be a real
        // change for the focus engine, and the view it names must exist, which it does only after the rebuild.
        focusedCard = nil
        // `ScrollViewReader.scrollTo(0)` cannot reach a poster the lazy stack has torn down — measured on the
        // owner's television and in the simulator from the seventh card on, where it did not scroll at all.
        // A new identity is a strip whose content starts at the leading edge, with poster 0 built.
        if reduceMotion {
            // Reduce Motion: no slide, the new strip is simply there. The focus assignment still waits one
            // main-actor turn, because the strip has to be committed before it can name a card inside it.
            stripGeneration += 1
            Task { @MainActor in
                focusedCard = 0
            }
        } else {
            withAnimation(.easeOut(duration: Self.returnTransitionDuration)) {
                stripGeneration += 1
            } completion: {
                // The incoming strip takes focus only once the transition ends, so it does not flash unfocused
                // (or steal focus mid-slide from a card that is on its way out).
                focusedCard = 0
            }
        }
    }

    /// The caption under the rail: the focused card's panel, or the trailing tile's own line while that tile
    /// holds focus. Both are inert and both sit where the viewer already looks.
    @ViewBuilder
    private var infoArea: some View {
        if let trailingTile, trailingIsFocused {
            // The same two-line block a poster's panel draws, so taking focus does not change the rail's
            // height and cannot move the rail or its panel.
            VStack(alignment: .leading, spacing: 6) {
                Text(trailingTile.caption)
                    .font(RailInfoPanel.titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RailInfoPanel.reservedMetadataLine
            }
            .padding(.horizontal, DesignTokens.screenInset)
            .padding(.top, RailInfoPanel.topPadding)
            .allowsHitTesting(false)
            // The tile carries the same words in its own accessibility label.
            .accessibilityHidden(true)
        } else {
            RailInfoPanel(
                release: infoRelease,
                episodeRanges: episodeRanges,
                probeIdentifier: infoProbeIdentifier
            )
        }
    }

    private var infoRelease: Release? {
        if let focusedID, let release = releases.first(where: { $0.id == focusedID }) {
            return release
        }
        return releases.first
    }

    // MARK: Prefetch

    /// Cards warmed while the rail is not yet focused: the default rail covers its visible window, the others
    /// just the first card their panel shows before focus arrives.
    private var initialPrefetchAhead: Int {
        takesDefaultFocus ? 8 : 1
    }

    /// Cards warmed ahead of the focused one. One card behind is always included for a Back press.
    private var focusedPrefetchAhead: Int {
        6
    }

    private func focusedIndex(in releases: [Release]) -> Int {
        if let focusedID, let index = releases.firstIndex(where: { $0.id == focusedID }) {
            return index
        }
        return 0
    }

    private func prefetchWindow(around index: Int, ahead: Int) {
        guard !releases.isEmpty else { return }
        let store = episodeRanges
        let tag = railIdentifier
        let releases = releases
        Task { await store.prefetch(releases: releases, tag: tag, around: index, ahead: ahead) }
    }

    private var header: some View {
        Text(title)
            .font(DesignTokens.Typography.railTitle)
            .foregroundStyle(.white)
            .padding(.horizontal, DesignTokens.screenInset)
            .accessibilityIdentifier("\(railIdentifier).title")
    }
}

/// What the tile at the end of a rail does and what it says while focused.
struct HomeRailTrailingTile {
    /// Line the caption panel shows while the tile holds focus.
    let caption: LocalizedStringKey
    /// Accessibility identifier of the tile.
    let identifier: String
    let action: () -> Void
}

/// The tile that ends a rail and leaves it: an arrow in the slot of a poster, so the rail keeps its rhythm.
///
/// The words are not on the tile: the rail's caption panel says them while the tile holds focus, exactly as it
/// does for a poster (``HomeRail/infoArea``), and the tile's accessibility label carries them for VoiceOver.
private struct HomeRailTrailingTileView: View {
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
        // Exactly the poster's box: width from the scale, height from the same 2:3 aspect ratio the artwork
        // uses. A shorter tile would change the rail's height when it takes focus.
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
