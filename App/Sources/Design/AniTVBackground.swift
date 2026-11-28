import SwiftUI

/// App-wide backdrop: a deep neutral gradient with a single accent bloom behind the header.
///
/// It exists so screens do not sit on a flat black rectangle while posters and glass controls
/// remain the brightest things on screen. A screen that owns a hero poster can hand it in, and the
/// top of the backdrop picks up a blurred, faded copy of the artwork — a real blur of the image, not
/// a gradient imitating one, with a linear scrim carrying it into the neutral base.
struct AniTVBackground: View {
    /// Poster to bleed into the top of the backdrop; `nil` keeps the plain gradient.
    var posterURL: URL?

    /// Height of the poster bleed. Matches the detail hero so the artwork fades out around the
    /// point where the hero ends instead of colouring the whole page.
    private static let bleedHeight: CGFloat = 760

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Palette.backdropTop, Palette.backdropBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            posterBleed
            RadialGradient(
                colors: [Palette.accent.opacity(0.22), .clear],
                center: .top,
                startRadius: 0,
                endRadius: 760
            )
            .frame(height: 760)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Blurred poster strip behind the hero, dimmed and faded into the backdrop.
    @ViewBuilder
    private var posterBleed: some View {
        if let posterURL {
            RemoteImage(url: posterURL)
                .frame(maxWidth: .infinity)
                .frame(height: Self.bleedHeight)
                .blur(radius: 56)
                .opacity(0.42)
                .clipped()
                .overlay {
                    // The scrim turns the blurred artwork into the same neutral top the other
                    // screens have, so the hero reads as part of the app rather than a separate page.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.28),
                            .init(color: Palette.backdropTop.opacity(0.55), location: 0.66),
                            .init(color: Palette.backdropBottom, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .mask {
                    LinearGradient(
                        colors: [.white, .white.opacity(0.9), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
    }
}
