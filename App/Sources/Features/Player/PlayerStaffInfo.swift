import AniLibertyKit
import SwiftUI
import UIKit

/// The «Работа над релизом» tab of the app's own player info panel.
///
/// The shape is the TV app's «В кадре»: one **horizontal** rail of portraits, each a rounded plaque of light
/// glass with the face, the nickname and the role on it — a card reads as a portrait, not as a grey tile.
enum PlayerStaffInfo {
    fileprivate static let cardWidth: CGFloat = 260
    fileprivate static let cardHeight: CGFloat = 368
    fileprivate static let cardCorner: CGFloat = 24
    fileprivate static let portraitSize: CGFloat = 210
    fileprivate static let portraitCorner: CGFloat = 20
    fileprivate static let cardPadding: CGFloat = 20
    fileprivate static let cardSpacing: CGFloat = 24
    fileprivate static let panePadding: CGFloat = 24

    /// Height of the rail, captions included.
    ///
    /// The sheet is aligned by its tallest tab, and a taller pane lifts the whole sheet towards the middle of the
    /// screen — which is why the rail stays one row of cards.
    static var paneHeight: CGFloat {
        cardHeight + panePadding * 2
    }

    /// The tab for `members`, or nothing at all when the release credits nobody.
    ///
    /// - Parameter members: Credits of the release being played.
    /// - Returns: A controller ready for `customInfoViewControllers`, or `nil` when there is nothing to show.
    @MainActor
    static func controller(for members: [PlaybackInfo.Member]) -> UIViewController? {
        guard !members.isEmpty else { return nil }
        let controller = UIHostingController(rootView: PlayerStaffInfoView(members: members))
        controller.title = String(localized: "player.info.staff")
        controller.view.backgroundColor = .clear
        controller.preferredContentSize = CGSize(width: 1200, height: paneHeight)
        return controller
    }
}

/// One rail of credits: the face and the name, focusable and scrolled by the remote.
struct PlayerStaffInfoView: View {
    let members: [PlaybackInfo.Member]

    @FocusState private var focusedID: String?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: PlayerStaffInfo.cardSpacing) {
                ForEach(members) { member in
                    card(for: member)
                }
            }
            // The platform's lift grows a focused card by about 7.7 %; the rail keeps that room on both sides.
            .padding(.horizontal, PlayerStaffInfo.panePadding + 8)
            .padding(.vertical, PlayerStaffInfo.panePadding)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.staffInfo")
        .onAppear { focusedID = members.first?.id }
    }

    /// One credit: the portrait on a plaque of light glass, the nickname and the role underneath.
    private func card(for member: PlaybackInfo.Member) -> some View {
        let isFocused = focusedID == member.id
        return Button {
            // Nothing opens from a credit: the card is here to be read, and Select has no work to do.
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                portrait(for: member)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: member.nickname)
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let role = member.role {
                        Text(verbatim: role)
                            .font(.system(size: 17))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(PlayerStaffInfo.cardPadding)
            .frame(width: PlayerStaffInfo.cardWidth, height: PlayerStaffInfo.cardHeight, alignment: .topLeading)
            // Light glass, not a solid tile: the card takes the colour of the video behind it.
            .background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: PlayerStaffInfo.cardCorner, style: .continuous)
            )
            // Focus lights the plaque up instead of drawing a ring around it.
            .overlay {
                RoundedRectangle(cornerRadius: PlayerStaffInfo.cardCorner, style: .continuous)
                    .fill(.white.opacity(isFocused ? 0.16 : 0))
            }
            // The platform's own focus effect is a white platter that swallows the face; a hover effect replaces
            // it with the lift the rails on «Главная» use, so the focused card grows by about 8 %.
            .hoverEffect(.lift)
        }
        .buttonStyle(PosterCardButtonStyle())
        .focused($focusedID, equals: member.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [member.nickname, member.role].compactMap(\.self).joined(separator: ", ")))
        .accessibilityIdentifier("player.staffCard")
    }

    /// The face, or the portrait silhouette while the bytes are on their way.
    ///
    /// The bytes come through the Kit's shared ``ImageCache`` — the same actor the posters use, with the app's
    /// one `User-Agent`, its disk buffer and its de-duplication. `AsyncImage` is deliberately not used here: it
    /// is the only way an image could leave the app without those three, and it would re-fetch every face on
    /// every open of the tab.
    @ViewBuilder
    private func portrait(for member: PlaybackInfo.Member) -> some View {
        if let url = member.avatarURL {
            AvatarImage(url: url) { placeholder(for: member) }
        } else {
            placeholder(for: member)
        }
    }

    /// A credit with no picture: a gradient of the app's own palette with the letter on it, so the card reads as
    /// a portrait rather than as a missing image.
    private func placeholder(for member: PlaybackInfo.Member) -> some View {
        RoundedRectangle(cornerRadius: PlayerStaffInfo.portraitCorner, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Palette.accent.opacity(0.55), Palette.backdropTop, .black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                Text(verbatim: member.initial)
                    .font(.system(size: 84, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(width: PlayerStaffInfo.portraitSize, height: PlayerStaffInfo.portraitSize)
    }
}

/// One face, loaded through the Kit's shared image cache.
///
/// Until the bytes are there it draws what it is given — the member's letter — so a card never shows a grey
/// rectangle or a photo glyph, and a failed load simply keeps the letter.
private struct AvatarImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: Placeholder

    @State private var image: UIImage?
    @State private var hasFailed = false

    var body: some View {
        ZStack {
            placeholder
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(width: PlayerStaffInfo.portraitSize, height: PlayerStaffInfo.portraitSize)
        .clipShape(RoundedRectangle(cornerRadius: PlayerStaffInfo.portraitCorner, style: .continuous))
        .task(id: url) {
            guard image == nil, !hasFailed else { return }
            do {
                let data = try await ImageCache.shared.data(for: url)
                guard !Task.isCancelled, let decoded = UIImage(data: data) else {
                    hasFailed = true
                    return
                }
                withAnimation(DesignTokens.Motion.reveal) {
                    image = decoded
                }
            } catch {
                hasFailed = true
            }
        }
        .accessibilityHidden(true)
    }
}
