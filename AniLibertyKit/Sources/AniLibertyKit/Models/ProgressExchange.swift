import Foundation

/// One successful answer of a progress endpoint: the HTTP status and the decoded value.
///
/// The status travels with the value because the progress endpoints document their answer bodies
/// loosely — the write answers «200» with no schema — and a sync layer wants to tell an accepted
/// write from an accepted-but-ignored one without guessing.
public struct ProgressAnswer<Value: Sendable & Equatable>: Sendable, Equatable {
    /// HTTP status the service answered with.
    public let status: Int
    /// Decoded value of the answer.
    public let value: Value
    /// Raw answer body, kept so a diagnostic run can show exactly what the service sent.
    public let payload: Data

    /// The answer body decoded as UTF-8.
    public var text: String {
        String(bytes: payload, encoding: .utf8) ?? ""
    }
}

/// The raw answer of a progress mutation.
///
/// A mutation does **not** throw on a non-2xx status: 422 (a rejected identifier), 403/401 (no or a
/// stale session) and 429 (too many writes) all carry a body worth keeping, and the caller decides
/// what they mean. Transport failures and cancellation still throw.
public struct ProgressMutation: Sendable, Equatable {
    /// HTTP status the service answered with.
    public let status: Int
    /// Raw answer body; empty when the service sent none.
    public let payload: Data

    /// Whether the service accepted the mutation.
    public var isAccepted: Bool {
        (200 ..< 300).contains(status)
    }

    /// The answer body decoded as UTF-8, for logs and for the diagnostic run.
    public var text: String {
        String(bytes: payload, encoding: .utf8) ?? ""
    }
}
