import AniLibertyKit
import SwiftUI
import UIKit

/// The «Работа над релизом» tab of the app's own player info panel.
///
/// The shape is the TV app's «В кадре», numbers taken from a photograph of the real panel: a rail of almost
/// square plaques of light glass, each with a round portrait, the nickname and the role centred under it.
enum PlayerStaffInfo {
    fileprivate static let cardWidth: CGFloat = 240
    fileprivate static let cardHeight: CGFloat = 222
    fileprivate static let cardCorner: CGFloat = 31
    fileprivate static let portraitSize: CGFloat = 138
    fileprivate static let cardSpacing: CGFloat = 22
    fileprivate static let cardTopPadding: CGFloat = 22
    fileprivate static let cardSidePadding: CGFloat = 10

    /// Height of the rail: exactly one card, with no air of its own.
    ///
    /// The sheet is as tall as its tallest tab, and the «Сведения» card is 229 pt. AVKit adds five points of its
    /// own padding around an info tab, so the card is 222 and the tab measures 227 — under the summary, which is
    /// what keeps «Сведения» where their own content wants them.
    static var paneHeight: CGFloat {
        cardHeight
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
        }
        // The rail starts at the panel's own inset, so the first card lines up with the «Сведения» tab; the
        // focus lift is allowed to overhang the scroll view, which is what keeps the left edge exact.
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.staffInfo")
        .onAppear { focusedID = members.first?.id }
    }

    /// One credit: a plaque of light glass with the round portrait and the two centred lines.
    private func card(for member: PlaybackInfo.Member) -> some View {
        let isFocused = focusedID == member.id
        return Button {
            // Nothing opens from a credit: the card is here to be read, and Select has no work to do.
        } label: {
            VStack(spacing: 6) {
                portrait(for: member)
                Text(verbatim: member.nickname)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let role = member.role {
                    Text(verbatim: role)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.top, PlayerStaffInfo.cardTopPadding)
            .padding(.horizontal, PlayerStaffInfo.cardSidePadding)
            .frame(width: PlayerStaffInfo.cardWidth, height: PlayerStaffInfo.cardHeight, alignment: .top)
            // Light glass, like the panel itself: the plaque takes the colour of the video behind it.
            .background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: PlayerStaffInfo.cardCorner, style: .continuous)
            )
            // Focus lights the plaque up; the growth is the platform's lift, and no ring is drawn.
            .overlay {
                RoundedRectangle(cornerRadius: PlayerStaffInfo.cardCorner, style: .continuous)
                    .fill(.white.opacity(isFocused ? 0.16 : 0))
            }
            // One contour only: the platform's own focus plate is off, and the card lights up and grows by
            // itself, the way the poster cards on «Главная» do.
            .scaleEffect(isFocused ? 1.05 : 1)
            .animation(DesignTokens.Motion.focus, value: isFocused)
        }
        .buttonStyle(PosterCardButtonStyle())
        .focusEffectDisabled()
        .focused($focusedID, equals: member.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [member.nickname, member.role].compactMap(\.self).joined(separator: ", ")))
        .accessibilityIdentifier("player.staffCard")
    }

    /// The face, or the portrait silhouette while the bytes are on their way.
    ///
    /// The bytes come through the Kit's shared ``ImageCache`` — the same actor the posters use, with the app's
    /// one `User-Agent`, its disk buffer and its de-duplication.
    @ViewBuilder
    private func portrait(for member: PlaybackInfo.Member) -> some View {
        if let url = member.avatarURL {
            AvatarImage(url: url) { placeholder(for: member) }
        } else {
            placeholder(for: member)
        }
    }

    /// A credit with no picture: the same circle, filled with the app's palette and the letter on it, so the
    /// card reads as a portrait rather than as a missing image.
    private func placeholder(for member: PlaybackInfo.Member) -> some View {
        Circle()
            // Light, like a face on the reference: a dark disc on a bright frame reads as a hole.
            .fill(.white.opacity(0.18))
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.28), lineWidth: 2)
            }
            .overlay {
                Text(verbatim: member.initial)
                    .font(.system(size: 46, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: PlayerStaffInfo.portraitSize, height: PlayerStaffInfo.portraitSize)
    }
}

/// One face, loaded through the Kit's shared image cache.
///
/// Until the bytes are there it draws what it is given — the member's circle with the letter — so a card never
/// shows a grey rectangle, and a failed load simply keeps the letter.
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
        .clipShape(Circle())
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
