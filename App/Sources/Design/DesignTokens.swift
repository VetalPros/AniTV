import SwiftUI

/// Single source of truth for layout, typography and motion used across the tvOS UI.
///
/// tvOS is a fixed-geometry, ten-foot platform: spacing is deliberately generous and type is
/// larger than its iOS counterpart so that it survives the focus halo and viewing distance.
enum DesignTokens {
    // MARK: Layout

    /// Horizontal breathing room between screen content and the display edges.
    static let screenInset: CGFloat = 72
    /// Space between the top of a section and its title. Clears the collapsed sidebar pill, which sits in
    /// the top-left corner (ADR 0028): the system already reserves 120 pt above the content (window safe
    /// area plus the `TabView`'s pill reserve) and the pill's body ends at about 109 pt, so this is our own
    /// last lever. Forty is the floor — 0 would leave 11 pt of clearance (ADR 0035).
    static let screenTopInset: CGFloat = 40
    /// Vertical rhythm between major blocks on a screen.
    static let sectionSpacing: CGFloat = 40
    /// Poster columns for the latest-releases grid (six posters fit a 1080p canvas comfortably).
    static let posterColumns = 6
    /// Gap of the six-column catalogue grid, where a poster never grows: six columns of 28 pt fit the canvas.
    static let gridSpacing: CGFloat = 28
    static let gridRowSpacing: CGFloat = 44
    /// Gap between the posters of a horizontal rail («Главная», «Расписание»).
    ///
    /// Wider than ``gridSpacing`` on purpose: a focused poster takes the platform's lift (~7.7 %), so at 28 pt
    /// the grown tile reaches into the next one. 48 pt leaves air on both sides of the focused card at every
    /// poster scale, and still fits four full tiles in the width the shell leaves at the 130 % default.
    static let railSpacing: CGFloat = 48
    /// 2:3 is the poster aspect ratio used by the upstream catalogue.
    static let posterAspectRatio: CGFloat = 2.0 / 3.0
    static let cardCornerRadius: CGFloat = 18
    /// Detail-screen poster. 420 pt wide is 2:3, so 630 pt tall: the hero is the first thing the
    /// viewer sees and has to carry the release at ten-foot distance.
    static let heroPosterWidth: CGFloat = 420

    // MARK: Typography

    enum Typography {
        static let screenTitle = Font.system(size: 46, weight: .bold, design: .rounded)
        static let screenSubtitle = Font.system(size: 21, weight: .medium)
        /// Header of a top-level screen: the same pair as ``screenTitle``/``screenSubtitle``, compressed so
        /// the block does not eat a fifth of the canvas. Kept separate because the detail and picker screens
        /// use the larger pair on purpose.
        static let screenTitleCompact = Font.system(size: 38, weight: .bold, design: .rounded)
        static let screenSubtitleCompact = Font.system(size: 18, weight: .medium)
        static let sectionTitle = Font.system(size: 27, weight: .semibold)
        /// Title of a home rail. One line above the posters, so it reads as a label rather than a screen
        /// header — but at the tvOS body size, because the owner reads it from the sofa (ADR 0035). Raised
        /// from 29 pt after he read it on his television: at 34 pt it holds its own against a focused poster.
        static let railTitle = Font.system(size: 34, weight: .semibold)
        static let detailTitle = Font.system(size: 54, weight: .bold, design: .rounded)
        static let detailOriginalTitle = Font.system(size: 28, weight: .medium)
        /// Detail-screen type. The release screen was too small at ten-foot distance, but `body` and
        /// `callout` are shared with the profile, settings, player and filters: raising them globally
        /// would reflow those screens, so the detail block has its own, larger scale.
        static let detailBody = Font.system(size: 26, weight: .regular)
        static let detailCallout = Font.system(size: 24, weight: .medium)
        /// The viewer's score caption above the stars.
        static let detailCaption = Font.system(size: 26, weight: .regular)
        /// Labels and vote counters of the three aggregate rating columns.
        static let detailRatingLabel = Font.system(size: 22, weight: .medium)
        /// Synopses are read in one full-width block, so they take the largest size of the screen.
        static let detailSynopsis = Font.system(size: 30, weight: .regular)
        static let body = Font.system(size: 20, weight: .regular)
        static let callout = Font.system(size: 17, weight: .medium)
        static let cardTitle = Font.system(size: 17, weight: .semibold)
        static let cardMeta = Font.system(size: 15, weight: .regular)
        /// Episode card of the panel: a narrower card read at ten-foot distance, so its title needs its own
        /// size instead of the shared ``cardTitle`` the grids and the profile use.
        static let episodeTitle = Font.system(size: 25, weight: .semibold)
        /// «N эпизод» under the episode title.
        static let episodeMeta = Font.system(size: 19, weight: .regular)
        /// Length pill in the episode card's corner.
        static let episodePill = Font.system(size: 18, weight: .regular)
        /// Only `GlassBadge` draws at this size: the detail chips and the access flags on posters.
        static let badge = Font.system(size: 22, weight: .semibold)
        // Posters take their caption sizes from the Kit's ``PosterMetrics`` instead: the viewer picks the
        // rail size in «Настройки». The `cardTitle`/`cardMeta` pair above stays for the extra blocks of the
        // release and the profile, which do not scale; the episode panel has its own trio below.
    }

    enum Motion {
        /// Focus changes and small layout reveals share one curve so the UI feels of one piece.
        static let focus = Animation.smooth(duration: 0.2)
        static let reveal = Animation.smooth(duration: 0.25)
    }
}

/// Brand palette. The accent value is duplicated in `Assets.xcassets/AccentColor` so that system
/// chrome (focus tint, progress indicators) and custom views agree.
enum Palette {
    static let accent = Color(red: 1.0, green: 0.34, blue: 0.30)
    static let backdropTop = Color(white: 0.12)
    static let backdropBottom = Color.black
    static let posterPlaceholder = Color(white: 0.17)
}

/// Glyph tone inside a `.glass` button, whose system focus effect is a light platter under a dark
/// label. The style recolours a label it owns, but not a glyph with an explicit colour, so such a
/// glyph drowns in the platter unless it follows the inversion. The state then reads through the
/// symbol's fill — a filled bookmark or heart. Measured on a focused «Смотреть»: the system's own
/// label is `#000000`; the accent reaches only ~2:1 against the platter, black ~15:1.
enum GlassGlyph {
    /// Pigmented while it carries a state, plain white otherwise.
    static func resting(active: Bool) -> Color {
        active ? Palette.accent : .white
    }

    /// Tone for a glyph that is `active` and may be holding focus.
    static func tint(active: Bool, isFocused: Bool) -> Color {
        isFocused ? .black : resting(active: active)
    }
}
