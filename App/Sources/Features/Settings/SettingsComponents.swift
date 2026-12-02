import SwiftUI

/// Geometry of the two-level «Настройки» page: a square tile with prose on the left, a column of capsule rows
/// on the right, exactly where the system settings of the Apple TV put them.
enum SettingsLayout {
    /// The tile beside the rows. A rounded square, not a circle: the system icon plate is one.
    static let tileSide: CGFloat = 540
    static let tileCornerRadius: CGFloat = 92
    /// Width of the right-hand column. 785 pt still leaves the caption inside it two or three lines at 17 pt.
    static let rowWidth: CGFloat = 785
    static let rowHeight: CGFloat = 62
    static let rowSpacing: CGFloat = 16
}

/// The page frame both levels share: a centred, muted title; the icon block on the left; the rows on the right,
/// pinned to the trailing edge of the screen.
struct SettingsPageScaffold<Rows: View>: View {
    let title: LocalizedStringKey
    let symbol: SettingsTileSymbol
    let explanation: LocalizedStringKey
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, DesignTokens.screenTopInset)

            HStack(alignment: .top, spacing: 40) {
                VStack(spacing: 30) {
                    SettingsTile(symbol: symbol)
                    Text(explanation)
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 500)
                }
                .frame(maxWidth: .infinity)

                rows()
                    .frame(width: SettingsLayout.rowWidth, alignment: .leading)
            }
            .padding(.horizontal, DesignTokens.screenInset)
            .padding(.top, 20)

            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The square plate beside the rows. The root draws the app's «AL» monogram in its ring; a section draws its
/// own symbol. No new asset is needed: the monogram is type, drawn at the size of the plate.
struct SettingsTile: View {
    let symbol: SettingsTileSymbol

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: SettingsLayout.tileCornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Palette.accent,
                            Color(red: 0.62, green: 0.08, blue: 0.14),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: SettingsLayout.tileCornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                }

            switch symbol {
            case .monogram:
                monogram
            case let .symbol(name):
                Image(systemName: name)
                    .font(.system(size: 190, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: SettingsLayout.tileSide, height: SettingsLayout.tileSide)
        .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
        .accessibilityHidden(true)
    }

    /// «AL» inside the ring, as on the app's own icon.
    private var monogram: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white.opacity(0.92), lineWidth: 7)
                .frame(width: 330, height: 330)
            Text(verbatim: "AL")
                .font(.system(size: 168, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}

/// Caps letters above a group of rows.
struct SettingsGroupLabel: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.system(size: 16, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(.secondary)
            .padding(.leading, 30)
    }
}

/// A muted explanation under a row. `fixedSize` keeps it whole: the accessibility label reads whole even when
/// the drawn line is cut, so the layout test measures its frame instead.
struct SettingsCaption: View {
    let text: LocalizedStringKey
    let identifier: String

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 30)
            .accessibilityIdentifier(identifier)
    }
}

/// What sits at the trailing edge of a capsule row.
enum SettingsRowTrailing {
    /// The row leads to another screen or to a menu.
    case chevron
    /// A switch, drawn as the system does but in the project's own capsule.
    case toggle
    /// The current value of a setting that is changed in place.
    case value(LocalizedStringKey)
    /// A value that is already a `Text` (a build number, a version, an acronym).
    case valueText(Text)
    /// A value and the hint that pressing the row opens something.
    case valueAndChevron(LocalizedStringKey)
    /// Nothing: a read-only line.
    case none
}

/// One capsule row. Focus turns it white with black text, as the system settings row does; without focus it is
/// dark glass, so a page of rows reads as one quiet column.
struct SettingsRowLabel: View {
    let title: LocalizedStringKey
    let trailing: SettingsRowTrailing
    let isFocused: Bool
    let isOn: Bool

    var body: some View {
        HStack(spacing: 18) {
            Text(title)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .lineLimit(1)

            Spacer(minLength: 12)

            accessory
        }
        .padding(.horizontal, 30)
        .frame(height: SettingsLayout.rowHeight)
        .frame(maxWidth: .infinity)
        .background(background)
        .contentShape(Capsule())
        .animation(DesignTokens.Motion.focus, value: isFocused)
    }

    @ViewBuilder
    private var accessory: some View {
        switch trailing {
        case .chevron:
            chevron
        case .toggle:
            switchIndicator
        case let .value(text):
            Text(text)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(isFocused ? Color.black.opacity(0.62) : Color.white.opacity(0.62))
                .monospacedDigit()
        case let .valueText(text):
            text
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(isFocused ? Color.black.opacity(0.62) : Color.white.opacity(0.62))
                .monospacedDigit()
        case let .valueAndChevron(text):
            HStack(spacing: 14) {
                Text(text)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.62) : Color.white.opacity(0.62))
                    .monospacedDigit()
                chevron
            }
        case .none:
            EmptyView()
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(isFocused ? Color.black.opacity(0.5) : Color.white.opacity(0.35))
            .accessibilityHidden(true)
    }

    /// The switch the row owns. Focused, its off track turns dark so it stays visible on the white plate.
    private var switchIndicator: some View {
        Capsule()
            .fill(trackColor)
            .frame(width: 54, height: 32)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 26, height: 26)
                    .padding(3)
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            }
            .accessibilityHidden(true)
    }

    private var trackColor: Color {
        if isOn {
            return Palette.accent
        }
        return isFocused ? Color.black.opacity(0.22) : Color.white.opacity(0.22)
    }

    @ViewBuilder
    private var background: some View {
        if isFocused {
            Capsule().fill(Color.white)
        } else {
            Capsule()
                .fill(Color.white.opacity(0.055))
                .glassEffect(.regular, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                }
        }
    }
}

/// Press feedback only: focus is drawn by ``SettingsRowLabel``, so the platform must not add its own platter.
struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

/// A row that leads somewhere: a section of the root, or the poster-size menu.
struct SettingsButtonRow: View {
    let identifier: String
    let title: LocalizedStringKey
    var trailing: SettingsRowTrailing = .chevron
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRowLabel(title: title, trailing: trailing, isFocused: isFocused, isOn: false)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(Text(title))
    }
}

/// A switch drawn as a row. A button, not a `Toggle`: a `Toggle` cannot turn its whole capsule white in focus,
/// and the row — not the switch — is the focus target on the television.
struct SettingsToggleRow: View {
    let identifier: String
    let title: LocalizedStringKey
    let isOn: Bool
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRowLabel(title: title, trailing: .toggle, isFocused: isFocused, isOn: isOn)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: isOn ? "1" : "0"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// A read-only line: the viewer can put the remote on it, but Select changes nothing.
struct SettingsInfoRow: View {
    let identifier: String
    let title: LocalizedStringKey
    let value: Text
    let isFocused: Bool

    var body: some View {
        SettingsRowLabel(title: title, trailing: .valueText(value), isFocused: isFocused, isOn: false)
            .focusable()
            .focusEffectDisabled()
            .accessibilityIdentifier(identifier)
            .accessibilityElement(children: .combine)
            .accessibilityValue(value)
    }
}

/// A muted line under the rows that reports a fact of the television rather than a setting of the app.
struct SettingsStatusLine: View {
    let text: LocalizedStringKey
    let identifier: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tv")
                .font(.system(size: 18, weight: .medium))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 17, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 30)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
