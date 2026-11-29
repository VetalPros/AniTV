import AniLibertyKit
import SwiftUI

/// One horizontal rail on «Главная»: a single-line title, captionless posters the remote walks left to right
/// (ADR 0031), and one caption panel below the rail that follows that focus.
///
/// A tile is as wide as the viewer chose in «Настройки» (``PosterScale``: 244 pt at 100 %, 366 pt at the
/// 150 % default) with the 28 pt rail gap. At the default scale four full posters and a bit over half of
/// the fifth fit in the ~1634 pt the shell leaves inside the sidebar's safe area: the rail still reads as
/// scrollable, and the focus halo of a 366 pt card (×1.04) keeps 13 pt of air to its neighbour.
///
/// The rail no longer repeats a caption under every poster. ``RailInfoPanel`` shows the title and metadata of
/// the card holding focus (the first card until the rail is focused), so the posters get the whole visual field
/// and the text is read once. A rail that pages (``LatestReleasesViewModel``) also reports the focused index,
/// which is how the model knows the viewer is close enough to the end to fetch the next page.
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

    /// The card whose caption is on display. `nil` until the first card appears, and again if the list is
    /// replaced without it; the panel then falls back to the first card.
    @State private var focusedID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: DesignTokens.gridSpacing) {
                    ForEach(Array(releases.enumerated()), id: \.element.id) { index, release in
                        PosterCard(
                            release: release,
                            style: .rail(scale),
                            takesDefaultFocus: takesDefaultFocus && index == 0,
                            identifier: cardIdentifier,
                            showsCaption: false,
                            onFocusChange: { focused in
                                guard focused else { return }
                                focusedID = release.id
                                onFocusIndexChange?(index)
                            },
                            action: {
                                onSelect(release)
                            }
                        )
                        .frame(width: scale.metrics.width)
                    }
                }
                .padding(.horizontal, DesignTokens.screenInset)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .accessibilityIdentifier(railIdentifier)
            RailInfoPanel(
                release: infoRelease,
                episodeRanges: episodeRanges,
                probeIdentifier: infoProbeIdentifier
            )
        }
        .onChange(of: releases) { _, releases in
            // A refreshed list that no longer holds the focused release must not leave a stranger's caption
            // under the rail; the panel falls back to the first card.
            if let focusedID, !releases.contains(where: { $0.id == focusedID }) {
                self.focusedID = nil
            }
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

    private var infoRelease: Release? {
        if let focusedID, let release = releases.first(where: { $0.id == focusedID }) {
            return release
        }
        return releases.first
    }

    private var header: some View {
        Text(title)
            .font(DesignTokens.Typography.railTitle)
            .foregroundStyle(.white)
            .padding(.horizontal, DesignTokens.screenInset)
    }
}
