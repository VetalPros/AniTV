import AniLibertyKit
import SwiftUI

/// One horizontal rail on «Главная» or «Расписание»: a single-line title, captionless posters the remote walks
/// left to right (ADR 0031), and one caption panel below the rail that follows that focus.
///
/// A poster is as wide as the viewer chose (``PosterScale``), with the 48 pt gap and the asymmetric top room
/// the platform's lift needs; the numbers and their reasons live in ``DesignTokens`` and ADR 0042.
///
/// ``RailInfoPanel`` reads the focused card's title and metadata once instead of repeating a caption under
/// every poster, and the rail warms the details around that card. A paging rail
/// (``LatestReleasesViewModel``) also reports the focused index, which is how the model fetches the next page.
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
    /// Whether the strip is on its way back to the first card.
    @State private var isReturning = false
    /// Focus holder for the flight home (see ``returnFocusAnchor``).
    @FocusState private var returnFocus: Bool
    /// Reduce Motion turns the return into an instant jump, as it does everywhere else in the app.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long the return takes. Deliberately **not** derived from the distance the viewer walked, so the return
    /// costs the same from the second card as from the sixtieth (ADR 0052, ADR 0054).
    private static let returnDuration: Double = 0.25

    /// Launch argument a UI test uses to stretch the return (`-uiTestingRailReturnScale 60`): a screen capture costs
    /// about a second, so a quarter-second flight would be over before the first frame existed. It multiplies the
    /// animation and its waits — same route, same anchors, same writes, only slower; without it the factor is 1.
    private static let returnScaleArgument = "-uiTestingRailReturnScale"

    /// The flight's stretch: 1 in production, the test's factor under ``returnScaleArgument``.
    private var returnScale: Double {
        let arguments = ProcessInfo.processInfo.arguments
        let next = arguments.firstIndex(of: Self.returnScaleArgument).map { arguments.index(after: $0) }
        guard let next, next < arguments.endIndex, let scale = Double(arguments[next]), scale >= 1 else { return 1 }
        return scale
    }

    /// Identity of the landmark at the strip's start (``railStartLandmark``).
    private static let railStartID = "rail.start"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            rail
            infoArea
        }
        .onChange(of: releases) { _, releases in
            // A refreshed list without the focused release must not leave a stranger's caption under the rail.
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
        .overlay(alignment: .topLeading) { refreshProbe }
        .overlay(alignment: .topLeading) { loadedCountProbe }
        // Beside the strip's scroll view, never inside it: see ``returnFocusAnchor``.
        .overlay(alignment: .topLeading) {
            if isReturning {
                returnFocusAnchor
            }
        }
    }

    // MARK: Rail

    /// The horizontal strip. Going back is a scroll to ``railStartLandmark``, so the strip keeps its identity and
    /// its cards. A focused card vetoes that scroll, so ``returnToStart()`` parks focus on ``returnFocusAnchor`` for
    /// the flight; the target is a landmark because a card is only reachable while the `LazyHStack` has it laid out.
    private var rail: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: DesignTokens.railSpacing) {
                    ForEach(Array(releases.enumerated()), id: \.element.id) { index, release in
                        posterCard(release: release, index: index, proxy: proxy)
                            .frame(width: scale.metrics.width)
                            // The identity is pinned to the position, not to the release: the feed only ever
                            // appends a page, so a position keeps its card for the whole life of the rail.
                            .id(index)
                    }

                    if let trailingTile {
                        trailingTileView(trailingTile, proxy: proxy)
                    }
                }
                .padding(.horizontal, DesignTokens.screenInset)
                // Asymmetric on purpose: the platform's lift grows a focused poster upwards as well as
                // sideways, and the bottom only has to keep the caption panel off the artwork.
                .padding(.top, 28)
                .padding(.bottom, 8)
                // Outside the horizontal inset and outside the lazy stack: laid out for the whole life of the
                // strip, unlike the first card, which the lazy stack tears down after a few screens.
                .background(alignment: .leading) {
                    railStartLandmark
                }
            }
            .scrollClipDisabled()
            .accessibilityIdentifier(railIdentifier)
        }
    }

    /// The always-present landmark that ``returnToStart()`` scrolls to.
    ///
    /// Measured with temporary probes: a scroll position is only reachable while the `LazyHStack` has that card
    /// laid out — from card 16 a write of position 12 was undone within 30 ms and position 0 never moved the
    /// content, while from card 2 position 0 worked. This landmark belongs to the strip, not to the lazy stack,
    /// so `scrollTo` reaches it from any distance; its offset is the content's own start.
    private var railStartLandmark: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .id(Self.railStartID)
            .accessibilityHidden(true)
    }

    /// The invisible point that holds focus for the flight home.
    ///
    /// Releasing the card's focus is not enough to free the scroll: measured, the engine puts focus straight back on
    /// the nearest visible card (from card 20 it chose card 14 about 15 ms later) or drops focus and the scroll
    /// commits after one frame — the strip stands still either way. This 1 pt focusable view parks focus for the
    /// flight; it sits beside the strip, not inside its scroll view, and exists only during a return.
    ///
    /// It is no `Button`: the platform draws its focus platter (the small white oval the owner saw on the television)
    /// around any focused control, and `.focusEffectDisabled()` did not stop that for a button — the frames in
    /// `HomeRailBackUITests` show the oval in the simulator too. A plain focusable view has nothing of its own to
    /// draw. It must stay at least 1 pt: a zero-size view is not a focusable target.
    private var returnFocusAnchor: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .focusable()
            .focusEffectDisabled()
            .focused($returnFocus)
            .accessibilityHidden(true)
    }

    /// One poster. Every card except the first answers Menu by returning to the start; the first has no handler on
    /// purpose, otherwise Menu would be swallowed and «Главная» (or «Расписание») could never be left.
    @ViewBuilder
    private func posterCard(release: Release, index: Int, proxy: ScrollViewProxy) -> some View {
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
            card.onExitCommand { returnToStart(using: proxy) }
        }
    }

    /// The arrow that ends the rail; Back on it goes to the start as well (it is never the first card).
    @ViewBuilder
    private func trailingTileView(_ tile: HomeRailTrailingTile, proxy: ScrollViewProxy) -> some View {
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
            view.onExitCommand { returnToStart(using: proxy) }
        }
    }

    /// Sends the rail back to its first poster: the strip scrolls to ``railStartLandmark``, and focus follows
    /// once the scroll has landed.
    private func returnToStart(using proxy: ScrollViewProxy) {
        guard let first = releases.first else { return }
        // Set here as well as in the card's callback: after a jump the first card may appear already focused, so
        // its `onChange` reports nothing and the panel would keep the previous caption.
        focusedID = first.id
        trailingIsFocused = false
        isReturning = true
        // Focus moves to the anchor before the strip travels: a held card and a released focus both end with the
        // strip standing still. The anchor enters the tree in this update, so the write and the scroll wait a turn.
        Task { @MainActor in
            returnFocus = true
            // A turn for the anchor to take focus: a focus change during the scroll cancels it as well.
            try? await Task.sleep(for: .milliseconds(32))
            // One constant duration, whatever the distance (ADR 0054). Reduce Motion jumps without animating.
            let duration = Self.returnDuration * returnScale
            withAnimation(reduceMotion ? nil : .easeOut(duration: duration)) {
                proxy.scrollTo(Self.railStartID, anchor: .leading)
            }
            // The animation's completion cannot time the focus write: measured, it fires ~30 ms after the scroll
            // starts. The durations are constants by design, so the wait is one too, with a frame to spare.
            let flight = reduceMotion ? 0 : duration
            try? await Task.sleep(for: .milliseconds(Int(flight * 1000) + 40))
            // The scroll has brought poster 0 on screen; the write names it.
            landFocusOnFirstCard()
        }
    }

    /// Puts focus on poster 0 and repeats the write: a focus state naming a card SwiftUI has not committed is dropped,
    /// and the scroll can land a frame before its card exists — measured once in eight runs from the sixth card, the
    /// engine then settled on the **second**. The repeat is idempotent.
    private func landFocusOnFirstCard(attempts: Int = 3) {
        focusedCard = 0
        guard attempts > 1 else {
            // The flight is over: the anchor leaves the tree and the first card keeps the focus.
            isReturning = false
            returnFocus = false
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(32 * returnScale)))
            landFocusOnFirstCard(attempts: attempts - 1)
        }
    }

    /// The caption under the rail: the focused card's panel, or the tile's own line while that tile holds focus.
    @ViewBuilder
    private var infoArea: some View {
        if let trailingTile, trailingIsFocused {
            // The same block a poster's panel draws: taking focus must not change the rail's height.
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
        releases.first { $0.id == focusedID } ?? releases.first
    }

    // MARK: Prefetch

    /// Cards warmed before the rail is focused: the default rail covers its window, the others just its first card.
    private var initialPrefetchAhead: Int {
        takesDefaultFocus ? 8 : 1
    }

    /// Cards warmed ahead of the focused one; one behind is always included for a Back press.
    private var focusedPrefetchAhead: Int {
        6
    }

    private func focusedIndex(in releases: [Release]) -> Int {
        releases.firstIndex { $0.id == focusedID } ?? 0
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

/// The tile that ends a rail and leaves it: an arrow in a poster's slot, so the rail keeps its rhythm. The words
/// are in the rail's caption panel (``HomeRail/infoArea``) and in the tile's accessibility label, not on it.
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
