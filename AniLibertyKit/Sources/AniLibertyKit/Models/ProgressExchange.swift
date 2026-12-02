import Foundation

/// One raw progress answer: the body, the status and the delay a `429` asked for.
///
/// The client's internal seam returns this instead of a tuple, which keeps the `large_tuple` lint
/// rule quiet and gives the fields names at every call site.
struct ProgressHTTPAnswer: Sendable {
    /// Response body; empty when the service sent none.
    let data: Data
    /// HTTP status.
    let status: Int
    /// Parsed `Retry-After` delay, when the service sent one.
    let retryAfter: TimeInterval?
}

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
    /// Delay the service asked for on a `429`, in seconds, when it sent a usable `Retry-After`.
    ///
    /// `nil` for every other status and for a `429` without the header; the sync layer then waits
    /// its own default.
    public let retryAfter: TimeInterval?

    /// Creates a mutation answer.
    ///
    /// - Parameters:
    ///   - status: HTTP status.
    ///   - payload: Raw answer body.
    ///   - retryAfter: Parsed `Retry-After` delay, when present.
    public init(status: Int, payload: Data, retryAfter: TimeInterval? = nil) {
        self.status = status
        self.payload = payload
        self.retryAfter = retryAfter
    }

    /// Whether the service accepted the mutation.
    public var isAccepted: Bool {
        (200 ..< 300).contains(status)
    }

    /// The answer body decoded as UTF-8, for logs and for the diagnostic run.
    public var text: String {
        String(bytes: payload, encoding: .utf8) ?? ""
    }
}
