import AniLibertyKit
import CryptoKit
import Foundation
import os

/// Sends the viewer's score without depending on the detail screen that asked for it.
///
/// The score used to be written from a task owned by the screen model, and that task was also the
/// request's only owner: leaving the release cancelled it, so a press made on the way out could be
/// lost with no message. The request now lives here — the model hands over `(releaseID, score)` and
/// this actor signs in and sends it, whether or not the screen still exists.
///
/// It also remembers the score the service confirmed with its own answer to the write, because the
/// service's read lags behind its write. Measured against the live service on 2026-11-29:
/// `POST …/rating {"score": 5}` answered `{"score": 5}`, and a `GET` five seconds later still
/// answered `6` (`Cache-Control: no-cache, private`, `cf-cache-status: DYNAMIC` — the origin, not a
/// CDN cache); the next app process, about ninety seconds after the write, saw `5`. A screen
/// reopened in that window therefore replaced the score the viewer just set with the previous one,
/// which is exactly what the owner reported. The remembered score outranks a contradicting read for
/// ``readGrace`` and is dropped as soon as the service agrees or the grace is over.
///
/// The memory is keyed by release, but a television can outlive a session: one viewer signs in,
/// rates, signs out, another signs in. A score is therefore remembered together with a *scope* — the
/// SHA-256 of the session token that actually sent the write. The token itself stays in the Keychain
/// and never reaches `UserDefaults`; the digest cannot be turned back into a token, and it is enough
/// to answer the only question the screen has: «did this session write that score?». A sign-in
/// always issues a new token, so after a sign-out the record of the previous viewer has a different
/// scope and is never shown to the next one.
actor ReleaseRatingWriter {
    /// A score the service confirmed with its own answer to a write, and when it did.
    struct Confirmation: Codable, Equatable, Sendable {
        /// Fingerprint of the session that sent the write; see ``scope(for:)``.
        let scope: String
        /// `nil` when the viewer removed the score.
        let score: Int?
        let date: Date
    }

    /// Process-wide writer: one write queue and one memory per release, shared by every screen.
    static let shared = ReleaseRatingWriter()

    /// How long a confirmed write outranks a contradicting read. The service caught up within about
    /// ninety seconds in the observation above; the margin covers a slower backend under load.
    static let readGrace: TimeInterval = 180

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DetailAccount")

    private let defaults: UserDefaults
    /// Tail of the write queue of each release: a newer press waits for the older write, so the
    /// service receives the picks in the order the viewer made them and the last press wins.
    private var tails: [Int: Task<Void, Never>] = [:]
    /// Latest queue generation of each release, used to drop a tail that is no longer needed.
    private var generations: [Int: Int] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Writing

    /// Sends `score` for `releaseID`, or removes the score when it is `nil`.
    ///
    /// The request runs in its own task, so cancelling the caller — which is what leaving the screen
    /// does — cannot drop it. A press made while an older write is still in flight is queued behind
    /// it instead of racing it.
    ///
    /// - Parameters:
    ///   - score: Score in `1...10`, or `nil` to remove the rating.
    ///   - releaseID: Release being rated.
    ///   - client: API client to send the request with.
    ///   - tokenStore: Session store; an empty store fails the write as unauthorised.
    /// - Returns: The rating the service answered with.
    /// - Throws: `AniLibertyError` mapped from the failure that occurred.
    func write(
        _ score: Int?,
        releaseID: Int,
        client: AniLibertyClient,
        tokenStore: AuthTokenStoring
    ) async throws -> ReleaseRating {
        let previous = tails[releaseID]
        let generation = (generations[releaseID] ?? 0) + 1
        generations[releaseID] = generation
        let task = Task {
            _ = await previous?.value
            guard let token = try await tokenStore.load(), !token.isEmpty else {
                throw AniLibertyError.httpStatus(401)
            }
            // The scope is taken from the token that actually sends this write, not from a later read.
            let scope = Self.scope(for: token)
            let rating: ReleaseRating = if let score {
                try await client.rateRelease(score, releaseID: releaseID, token: token)
            } else {
                try await client.removeRating(releaseID: releaseID, token: token)
            }
            return (rating, scope)
        }
        tails[releaseID] = Task { _ = try? await task.value }
        defer {
            if generations[releaseID] == generation {
                generations[releaseID] = nil
                tails[releaseID] = nil
            }
        }

        let rating: ReleaseRating
        let scope: String
        do {
            (rating, scope) = try await task.value
        } catch {
            let mapped = AniLibertyError.mapped(error)
            // Logged here, not in the screen model: the model may be gone by the time this fails.
            Self.logger.error(
                "Rating failed for release \(releaseID, privacy: .public): \(String(describing: mapped), privacy: .public)"
            )
            if case let .httpStatus(status) = mapped, status == 401 || status == 403 {
                // The session was refused: nothing it remembered can be shown either.
                forget(releaseID: releaseID)
            }
            throw error
        }
        remember(rating.score, releaseID: releaseID, scope: scope)
        Self.logger.info(
            "Rating for release \(releaseID, privacy: .public) is now \(rating.score ?? 0, privacy: .public)"
        )
        return rating
    }

    /// Waits until no write for `releaseID` is in flight.
    ///
    /// A screen that reopens right after a press must read the rating *after* that press reached the
    /// service, otherwise it sees the state from before it.
    func settle(releaseID: Int) async {
        let tail = tails[releaseID]
        await tail?.value
    }

    // MARK: Remembering

    /// The score the service confirmed recently, when a contradicting read must not overrule it.
    ///
    /// - Parameters:
    ///   - releaseID: Release to look up.
    ///   - scope: Fingerprint of the current session, from ``scope(for:)``.
    ///   - now: Instant to judge the record against; injectable for tests.
    /// - Returns: The confirmation, or `nil` when there is none, it belongs to another session or
    ///   it is older than ``readGrace``.
    func confirmed(releaseID: Int, scope: String, now: Date = Date()) -> Confirmation? {
        guard let data = defaults.data(forKey: Self.key(for: releaseID)) else { return nil }
        guard let confirmation = try? JSONDecoder().decode(Confirmation.self, from: data) else {
            // A record written before the scope existed cannot be tied to anybody: drop it.
            forget(releaseID: releaseID)
            return nil
        }
        guard confirmation.scope == scope else {
            // Another session wrote it. It is left alone — that session may come back — and this one
            // gets nothing from it.
            return nil
        }
        guard now.timeIntervalSince(confirmation.date) < Self.readGrace else {
            forget(releaseID: releaseID)
            return nil
        }
        return confirmation
    }

    /// Fingerprint of a session token, used as the scope of a remembered score.
    ///
    /// The token itself never leaves the Keychain: only its SHA-256 digest is stored next to the
    /// score, and a digest cannot be turned back into a token. A new pairing issues a new token, so
    /// the record of a previous viewer stops matching the moment somebody else signs in.
    ///
    /// - Parameter token: Session token the write is sent with.
    /// - Returns: Lowercase hexadecimal SHA-256 of the token.
    static func scope(for token: String) -> String {
        SHA256.hash(data: Data(token.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// Drops the remembered score: the service has caught up or its value is the one to show.
    ///
    /// - Parameter releaseID: Release whose record is no longer needed.
    func forget(releaseID: Int) {
        defaults.removeObject(forKey: Self.key(for: releaseID))
    }

    private func remember(_ score: Int?, releaseID: Int, scope: String) {
        let confirmation = Confirmation(scope: scope, score: score, date: Date())
        guard let data = try? JSONEncoder().encode(confirmation) else { return }
        defaults.set(data, forKey: Self.key(for: releaseID))
    }

    private static func key(for releaseID: Int) -> String {
        "detail.rating.confirmed.\(releaseID)"
    }
}
