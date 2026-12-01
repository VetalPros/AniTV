import AniLibertyKit
import SwiftUI
import UIKit

/// The «Работа над релизом» tab of the system player's info panel.
///
/// The panel is the one place where the viewer can look up who made the release without leaving playback, so
/// the tab is handed to AVKit through `AVPlayerViewController.customInfoViewControllers`: the system draws the
/// tab strip, takes the tab's title from the controller and aligns every tab by the tallest one. The list is a
/// reference, not a menu — nothing in it takes focus (AVKit moves between tabs, not inside them).
enum PlayerStaffInfo {
    /// Height of one row: the avatar circle plus its padding.
    fileprivate static let avatarSize: CGFloat = 56
    fileprivate static let rowHeight: CGFloat = 64
    fileprivate static let rowSpacing: CGFloat = 12
    fileprivate static let verticalPadding: CGFloat = 24
    /// Ceiling of the pane: the info panel is a sheet, and a list taller than it would be cut instead of read.
    private static let maximumHeight: CGFloat = 560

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
        controller.preferredContentSize = CGSize(width: 1040, height: height(for: members.count))
        return controller
    }

    /// Height of the pane for `count` rows, capped so the sheet never runs past its own bounds.
    private static func height(for count: Int) -> CGFloat {
        let rows = CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing
        return min(maximumHeight, rows + verticalPadding * 2)
    }
}

/// One line per credit: the avatar or the first letter, the nickname and the role under it.
private struct PlayerStaffInfoView: View {
    let members: [PlaybackInfo.Member]

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: PlayerStaffInfo.rowSpacing) {
            ForEach(members) { member in
                HStack(spacing: 16) {
                    avatar(for: member)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: member.nickname)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let role = member.role {
                            Text(verbatim: role)
                                .font(.system(size: 19))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: PlayerStaffInfo.rowHeight)
            }
        }
    }

    /// The avatar, or the letter while it is on its way.
    ///
    /// The bytes come through the Kit's shared ``ImageCache`` — the same actor the posters use, with the app's
    /// one `User-Agent`, its disk buffer and its de-duplication. `AsyncImage` is deliberately not used here: it
    /// is the only way an image could leave the app without those three, and it would re-fetch every avatar on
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
        Circle()
            .fill(Color.white.opacity(0.14))
            .frame(width: PlayerStaffInfo.avatarSize, height: PlayerStaffInfo.avatarSize)
            .overlay {
                Text(verbatim: member.initial)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }
    }

    var body: some View {
        ScrollView(.vertical) {
            rows
                .padding(.horizontal, 8)
                .padding(.vertical, PlayerStaffInfo.verticalPadding)
        }
        // The list is a reference: the remote never walks into it, and VoiceOver reads the whole pane as one
        // block of the tab it belongs to.
        .focusable(false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.staffInfo")
    }
}

/// One avatar, loaded through the Kit's shared image cache.
///
/// Until the bytes are there it draws what it is given — the member's letter — so the row never shows a grey
/// circle or a photo glyph, and a failed load simply keeps the letter.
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
        .clipShape(Circle())
        .task(id: url) {
            guard image == nil, !hasFailed else { return }
            do {
                let data = try await ImageCache.shared.data(for: url)
                guard !Task.isCancelled, let decoded = UIImage(data: data) else {
                    hasFailed = true
                    return
                }
                withAnimation(DesignTokens.Motion.focus) {
                    image = decoded
                }
            } catch {
                hasFailed = true
            }
        }
        .accessibilityHidden(true)
    }
}
