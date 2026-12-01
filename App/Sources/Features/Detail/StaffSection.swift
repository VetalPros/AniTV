import AniLibertyKit
import SwiftUI

/// The «Работа над релизом» block of the release page: everyone the service credits on the release,
/// five to a row, each with a picture and a role.
///
/// The data arrives inline with the release (`members`), so this block costs no request: the detail
/// payload has carried it all along. Most credits have no account behind them, so the site — and this
/// card — draw the first letter of the nickname in a circle instead of an avatar.
struct StaffSection: View {
    let members: [ReleaseMember]

    /// Five cards to a row: a credit is small, and five fit the 1080p canvas without shrinking the
    /// nickname to a whisper.
    private static let columns = 5
    /// Gap of the grid, wide enough for the focus lift of a card.
    private static let spacing: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            grid
        }
        .focusSection()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("detail.staff.title")
                .font(DesignTokens.Typography.sectionTitle)
                .foregroundStyle(.white)
                .accessibilityIdentifier("detail.staffTitle")
            Text("detail.staff.count \(members.count)")
                .font(DesignTokens.Typography.detailCallout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier("detail.staffCount")
        }
    }

    /// 36 pt both ways: the platform's lift grows a focused card by about 7.7 % (≈ 12 pt a side on these
    /// cards), and at the old 20 pt the neighbour of the focused credit was overlapped.
    private var grid: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .leading),
                count: Self.columns
            ),
            alignment: .leading,
            spacing: Self.spacing
        ) {
            ForEach(members) { member in
                StaffCard(member: member)
            }
        }
    }
}

/// One credit: avatar or initial, nickname on one line and the role under it in grey.
private struct StaffCard: View {
    let member: ReleaseMember

    @FocusState private var isFocused: Bool
    /// The platform's lift is a scale animation; Reduce Motion switches it off, so focus needs a
    /// static cue of its own — the same rule the poster and episode cards follow.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let avatarSize: CGFloat = 64

    var body: some View {
        // A card is focusable like every other card on the screen, but there is nothing behind a
        // credit to open: Select is a no-op on purpose. It is not a `Button`, so VoiceOver does not
        // announce an action that does not exist.
        card
            .hoverEffect(.lift, isEnabled: !reduceMotion)
            .focusable()
            .focused($isFocused)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityLabel))
            .accessibilityIdentifier("detail.staffCard")
    }

    private var card: some View {
        HStack(spacing: 14) {
            avatar
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: member.nickname)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                // The role label is localised by the service («Озвучка», «Работа со звуком»), so it is
                // data rather than a string of ours.
                if let role = member.roleTitle {
                    Text(verbatim: role)
                        .font(DesignTokens.Typography.cardMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous))
        .overlay { focusRing }
    }

    @ViewBuilder
    private var avatar: some View {
        if let url = member.avatarURL {
            RemoteImage(url: url)
                .frame(width: Self.avatarSize, height: Self.avatarSize)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: Self.avatarSize, height: Self.avatarSize)
                .overlay {
                    Text(verbatim: member.initial)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                }
        }
    }

    /// Static focus cue for Reduce Motion, where the platform effect is switched off.
    @ViewBuilder
    private var focusRing: some View {
        if reduceMotion, isFocused {
            RoundedRectangle(cornerRadius: DesignTokens.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 3)
        }
    }

    private var accessibilityLabel: String {
        guard let role = member.roleTitle else {
            return member.nickname
        }
        return "\(member.nickname), \(role)"
    }
}
