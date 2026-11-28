import AniLibertyKit
import SwiftUI

/// One-line feedback an account-backed control can produce on the detail screen.
///
/// The favourite heart, the rating block and the collection button all speak the same language: an
/// invitation to pair this TV, a message that the session has expired, or the service's own failure.
/// Sharing the type keeps the three surfaces from drifting in wording and tone.
enum DetailAccountMessage: Equatable {
    /// No session on this TV; nothing was sent.
    case signedOut
    /// The service rejected the stored token with 401/403.
    case expired
    /// Any other failure, already mapped from the service.
    case failed(AniLibertyError)

    /// Whether the message reports a failure rather than an invitation.
    var isFailure: Bool {
        switch self {
        case .signedOut: false
        case .expired, .failed: true
        }
    }
}

/// Renders a ``DetailAccountMessage`` in the detail screen's one-line feedback style.
struct DetailAccountMessageView: View {
    let message: DetailAccountMessage
    /// Accessibility identifier the screen publishes for this line.
    let identifier: String

    var body: some View {
        Group {
            switch message {
            case .signedOut:
                Text("detail.account.signedOut")
                    .foregroundStyle(.secondary)
            case .expired:
                Text("detail.account.expired")
                    .foregroundStyle(Palette.accent)
            case let .failed(error):
                Text(error.userMessageKey)
                    .foregroundStyle(Palette.accent)
            }
        }
        .font(DesignTokens.Typography.callout)
        .accessibilityIdentifier(identifier)
    }
}
