import AniLibertyKit
import Foundation
import Observation
import os

/// Everything the release detail screen knows about the signed-in viewer: favourites, the viewer's
/// own score and the release's collection.
///
/// It is a separate observable object because the screen's own model is already busy with the release,
/// playback and progress, and because all three account surfaces share one token read, one failure
/// vocabulary and one optimistic-rollback policy. Nothing account-backed runs without a token.
@MainActor
@Observable
final class ReleaseAccountModel {
    /// Whether this TV has a session, as far as the screen needs to know.
    enum State: Equatable {
        /// The token store has not answered yet.
        case unknown
        /// No session; account surfaces explain how to pair.
        case signedOut
        /// A session exists; requests are allowed.
        case signedIn
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DetailAccount")

    let releaseID: Int

    private(set) var state: State = .unknown
    private(set) var isFavorite = false
    /// One-line feedback under the favourite heart.
    private(set) var favoriteMessage: DetailAccountMessage?
    /// One-line feedback under the rating block.
    private(set) var ratingMessage: DetailAccountMessage?
    /// One-line feedback under the collection button.
    private(set) var collectionMessage: DetailAccountMessage?

    /// The viewer's score as shown by the star row; `0` means «not rated».
    private(set) var ratingScore = 0
    /// The last score the service confirmed; `nil` means the release is not rated.
    private(set) var myRating: Int?
    /// The collection the release is in, when the service knows one.
    private(set) var collection: CollectionType?
    /// A collection mutation is in flight; the menu does not send a second one while it runs.
    private(set) var isCollectionBusy = false

    @ObservationIgnored private let client: AniLibertyClient
    /// Session store; the token it returns is used locally and never kept on this type.
    @ObservationIgnored private let tokenStore: AuthTokenStoring
    /// Sends score writes and remembers what the service confirmed, outliving this screen.
    @ObservationIgnored private let ratingWriter: ReleaseRatingWriter
    @ObservationIgnored private var favoriteIDs: Set<Int> = []
    /// In-flight score request; a newer press cancels it so only the last pick is applied to the row.
    @ObservationIgnored private var ratingTask: Task<Void, Never>?
    /// Incremented on every press. A response that belongs to an older press is ignored, so a slow
    /// answer cannot overwrite a newer score the viewer has already chosen.
    @ObservationIgnored private var ratingRequestID = 0

    init(
        releaseID: Int,
        client: AniLibertyClient,
        tokenStore: AuthTokenStoring,
        ratingWriter: ReleaseRatingWriter = .shared
    ) {
        self.releaseID = releaseID
        self.client = client
        self.tokenStore = tokenStore
        self.ratingWriter = ratingWriter
    }

    // MARK: Loading

    /// Reads the session, the viewer's score and the collection in parallel.
    ///
    /// A failure only decorates its own block; it never turns the release screen into an error.
    func load() async {
        guard let token = try? await tokenStore.load(), !token.isEmpty else {
            state = .signedOut
            ratingMessage = .signedOut
            return
        }
        state = .signedIn
        async let rating: Void = loadRating(token: token)
        async let collection: Void = loadCollection(token: token)
        _ = await (rating, collection)
    }

    private func loadRating(token: String) async {
        // A score pressed on the screen that just closed may still be in flight: read after it.
        await ratingWriter.settle(releaseID: releaseID)
        do {
            let rating = try await client.releaseRating(releaseID: releaseID, token: token)
            guard !Task.isCancelled else { return }
            let confirmed = await ratingWriter.confirmed(
                releaseID: releaseID,
                scope: ReleaseRatingWriter.scope(for: token)
            )
            if let confirmed, confirmed.score != rating.score {
                // The service's read lags behind its own write: a freshly confirmed score is the
                // truth until the service catches up, otherwise the screen shows the old one again.
                myRating = confirmed.score
                ratingScore = confirmed.score ?? 0
                Self.logger.info(
                    "Rating for release \(self.releaseID, privacy: .public) read as \(rating.score ?? 0, privacy: .public), keeping confirmed \(confirmed.score ?? 0, privacy: .public)"
                )
            } else {
                await ratingWriter.forget(releaseID: releaseID)
                myRating = rating.score
                ratingScore = rating.score ?? 0
                Self.logger.info(
                    "Rating state for release \(self.releaseID, privacy: .public) is \(rating.score ?? 0, privacy: .public)"
                )
            }
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            if Self.isUnauthorized(mapped) {
                // The session was refused, so nothing this session remembered can be shown either.
                await ratingWriter.forget(releaseID: releaseID)
            }
            ratingMessage = Self.message(for: error)
            Self.logger
                .error("Rating state failed: \(String(describing: mapped), privacy: .public)")
        }
    }

    private func loadCollection(token: String) async {
        do {
            let membership = try await client.collectionMembership(for: releaseID, token: token)
            guard !Task.isCancelled else { return }
            collection = membership
        } catch {
            guard !Task.isCancelled else { return }
            collectionMessage = Self.message(for: error)
            Self.logger.error(
                "Collection state failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
            )
        }
    }

    /// Reads the signed-in state and the favourites of this release.
    ///
    /// Called once when the screen opens and again on return, so the heart matches the site after the
    /// player or another tab. Focus moves deliberately do not trigger it.
    func loadFavoritesState() async {
        guard let token = try? await tokenStore.load(), !token.isEmpty else {
            state = .signedOut
            isFavorite = false
            favoriteIDs = []
            return
        }
        state = .signedIn
        do {
            let ids = try await client.favoriteReleaseIDs(token: token)
            guard !Task.isCancelled else { return }
            favoriteIDs = Set(ids)
            isFavorite = favoriteIDs.contains(releaseID)
        } catch {
            guard !Task.isCancelled else { return }
            let mapped = AniLibertyError.mapped(error)
            if Self.isUnauthorized(mapped) {
                isFavorite = false
                favoriteMessage = .expired
                return
            }
            Self.logger.error("Favourites state failed: \(String(describing: mapped), privacy: .public)")
            favoriteMessage = .failed(mapped)
        }
    }

    // MARK: Favourites

    /// Flips the favourite state optimistically and rolls back when the call fails.
    ///
    /// Signed out, nothing is sent: the screen explains how to pair this TV instead.
    func toggleFavorite() async {
        favoriteMessage = nil
        guard let token = try? await tokenStore.load(), !token.isEmpty else {
            state = .signedOut
            favoriteMessage = .signedOut
            return
        }
        state = .signedIn
        let wasFavorite = isFavorite
        isFavorite.toggle()
        do {
            let ids = isFavorite
                ? try await client.addFavorites([releaseID], token: token)
                : try await client.removeFavorites([releaseID], token: token)
            guard !Task.isCancelled else { return }
            favoriteIDs = Set(ids)
            isFavorite = favoriteIDs.contains(releaseID)
            Self.logger.info(
                "Favourite toggled for release \(self.releaseID, privacy: .public); service reports \(ids.count, privacy: .public) favourites"
            )
            NotificationCenter.default.post(name: .anitvFavoritesChanged, object: nil)
        } catch {
            guard !Task.isCancelled else { return }
            isFavorite = wasFavorite
            let mapped = AniLibertyError.mapped(error)
            if Self.isUnauthorized(mapped) {
                favoriteMessage = .expired
                return
            }
            favoriteMessage = .failed(mapped)
            Self.logger.error("Favourite toggle failed: \(String(describing: mapped), privacy: .public)")
        }
    }

    /// Clears the feedback line, so it disappears as soon as the viewer acts again.
    func clearFavoriteMessage() {
        favoriteMessage = nil
    }

    // MARK: Rating

    /// Whether the star row may take focus. Signed out, the block explains how to pair instead.
    var canRate: Bool {
        state != .signedOut
    }

    /// Applies the star the viewer pressed with Select.
    ///
    /// Pressing the star that already carries the score takes the rating back: the site behaves the
    /// same way, and it is the only way to clear a score from the remote. The change is optimistic —
    /// the row and its caption update before the request — and a failure restores the last score the
    /// service confirmed. A newer press ignores the answer to an older one, so a slow response cannot
    /// overwrite the score the viewer picked afterwards.
    ///
    /// The request itself is handed to ``ReleaseRatingWriter`` before this task reads `self`, so
    /// leaving the screen — which cancels the task — cannot drop the press.
    ///
    /// - Parameter score: Star that was pressed, `1...10`.
    func selectRating(_ score: Int) {
        let clamped = min(max(score, 0), 10)
        guard state != .signedOut else {
            ratingMessage = .signedOut
            return
        }
        let target: Int? = clamped == ratingScore ? nil : clamped
        ratingScore = target ?? 0
        ratingMessage = nil
        ratingRequestID += 1
        let requestID = ratingRequestID
        ratingTask?.cancel()
        let writer = ratingWriter
        let releaseID = releaseID
        let client = client
        let tokenStore = tokenStore
        ratingTask = Task { [weak self] in
            let result: Result<ReleaseRating, any Error>
            do {
                let rating = try await writer.write(
                    target,
                    releaseID: releaseID,
                    client: client,
                    tokenStore: tokenStore
                )
                result = .success(rating)
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            applyRating(result, requestID: requestID)
        }
    }

    /// Reconciles one answer with the row, unless a newer press has taken over in the meantime.
    private func applyRating(_ result: Result<ReleaseRating, any Error>, requestID: Int) {
        guard requestID == ratingRequestID else { return }
        switch result {
        case let .success(rating):
            myRating = rating.score
            ratingScore = rating.score ?? 0
            ratingMessage = nil
        case let .failure(error):
            ratingScore = myRating ?? 0
            // A refused write already forgot the remembered score; this only words it for the row.
            ratingMessage = Self.message(for: error)
        }
    }

    // MARK: Collection

    /// Whether the «В коллекцию» button may open the collection menu.
    var canEditCollection: Bool {
        state != .signedOut
    }

    /// Confirms the collection menu may open, or explains why it cannot: signed out, nothing is sent.
    ///
    /// - Returns: `true` when the menu may open.
    func requestCollectionEditing() -> Bool {
        switch state {
        case .signedOut:
            collectionMessage = .signedOut
            return false
        case .unknown, .signedIn:
            collectionMessage = nil
            return true
        }
    }

    /// Moves the release into `type`, or removes it from every collection when `type` is `nil`.
    ///
    /// The change is optimistic: the button and the menu update immediately, and a failure restores
    /// the previous collection and returns the message the button shows underneath.
    ///
    /// - Parameter type: Destination collection, or `nil` to remove it.
    /// - Returns: Why the change failed, or `nil` when it was applied.
    func setCollection(_ type: CollectionType?) async -> DetailAccountMessage? {
        guard state != .signedOut else {
            collectionMessage = .signedOut
            return .signedOut
        }
        guard let token = try? await tokenStore.load(), !token.isEmpty else {
            state = .signedOut
            collectionMessage = .signedOut
            return .signedOut
        }
        guard !isCollectionBusy else { return nil }

        let previous = collection
        collection = type
        collectionMessage = nil
        isCollectionBusy = true
        defer { isCollectionBusy = false }

        do {
            let memberships: [CollectionMembership] = if let type {
                try await client.addToCollection(releaseID, collection: type, token: token)
            } else {
                try await client.removeFromCollections(releaseID, token: token)
            }
            guard !Task.isCancelled else { return nil }
            let server = memberships.first { $0.releaseID == releaseID }?.collection
            collection = type == nil ? nil : (server ?? type)
            Self.logger.info(
                "Release \(self.releaseID, privacy: .public) collection is \(self.collection?.rawValue ?? "none", privacy: .public)"
            )
            // «Медиатека» owns the collection rails and this screen cannot reach it: the change travels as a
            // notification so the rail is right before the viewer goes back, with no relaunch and no timer.
            NotificationCenter.default.post(name: .anitvCollectionsChanged, object: nil)
            return nil
        } catch {
            guard !Task.isCancelled else { return nil }
            collection = previous
            let message = Self.message(for: error)
            collectionMessage = message
            Self.logger.error(
                "Collection change failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)"
            )
            return message
        }
    }

    // MARK: Errors

    private static func isUnauthorized(_ error: AniLibertyError) -> Bool {
        if case let .httpStatus(status) = error {
            return status == 401 || status == 403
        }
        return false
    }

    private static func message(for error: any Error) -> DetailAccountMessage {
        let mapped = AniLibertyError.mapped(error)
        return isUnauthorized(mapped) ? .expired : .failed(mapped)
    }
}
