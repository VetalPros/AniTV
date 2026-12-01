import AniLibertyKit
import SwiftUI
import UIKit

/// The «Работа над релизом» tab of the system player's info panel.
///
/// The panel is the one place where the viewer can look up who made the release without leaving playback, so
/// the tab is handed to AVKit through `AVPlayerViewController.customInfoViewControllers`: the system draws the
/// tab strip, takes the tab's title from the controller and aligns every tab by the tallest one.
///
/// The shape is the one the TV app uses for «В кадре»: one **horizontal** rail of cards, each a face with the
/// nickname and the role under it, and nothing else — which keeps the pane low enough for the sheet to sit at the
/// bottom of the screen instead of floating in the middle of it.
enum PlayerStaffInfo {
    fileprivate static let avatarSize: CGFloat = 168
    fileprivate static let cardWidth: CGFloat = 200
    fileprivate static let cardSpacing: CGFloat = 24
    fileprivate static let panePadding: CGFloat = 20

    /// Height of the pane: one rail of cards, captions included.
    ///
    /// The sheet is aligned by its tallest tab, and a taller pane lifts the whole sheet towards the middle of the
    /// screen — the reason the old column was a visual defect even though the content was right.
    static var paneHeight: CGFloat {
        avatarSize + 16 + 62 + panePadding * 2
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
        controller.preferredContentSize = CGSize(width: 1040, height: paneHeight)
        return controller
    }
}

/// One rail of credits: the face and the name, focusable and scrolled by the remote.
private struct PlayerStaffInfoView: View {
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

    /// One credit: the face on its plaque, the nickname and the role underneath.
    private func card(for member: PlaybackInfo.Member) -> some View {
        let isFocused = focusedID == member.id
        return Button {
            // Nothing opens from a credit: the card is here to be read, and Select has no work to do.
        } label: {
            VStack(spacing: 12) {
                avatar(for: member)
                VStack(spacing: 2) {
                    Text(verbatim: member.nickname)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let role = member.role {
                        Text(verbatim: role)
                            .font(.system(size: 17))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(16)
            .frame(width: PlayerStaffInfo.cardWidth)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(isFocused ? 0.9 : 0.12), lineWidth: isFocused ? 3 : 1)
            }
            // The platform's own focus effect is a white platter that swallows the face. A hover effect of our
            // own replaces it with the lift the rails on «Главная» use, so the card grows instead of turning
            // into a white rectangle.
            .hoverEffect(.lift)
        }
        .buttonStyle(PosterCardButtonStyle())
        .focused($focusedID, equals: member.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [member.nickname, member.role].compactMap(\.self).joined(separator: ", ")))
        .accessibilityIdentifier("player.staffCard")
    }

    /// The face, or the letter while the bytes are on their way.
    ///
    /// The bytes come through the Kit's shared ``ImageCache`` — the same actor the posters use, with the app's
    /// one `User-Agent`, its disk buffer and its de-duplication. `AsyncImage` is deliberately not used here: it
    /// is the only way an image could leave the app without those three, and it would re-fetch every face on
    /// every open of the tab.
    @ViewBuilder
    private func avatar(for member: PlaybackInfo.Member) -> some View {
        if let url = member.avatarURL {
            AvatarImage(url: url) { letter(for: member) }
        } else {
            letter(for: member)
        }
    }

    private func letter(for member: PlaybackInfo.Member) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.14))
            .frame(width: PlayerStaffInfo.avatarSize, height: PlayerStaffInfo.avatarSize)
            .overlay {
                Text(verbatim: member.initial)
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }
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
        .frame(width: PlayerStaffInfo.avatarSize, height: PlayerStaffInfo.avatarSize)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
