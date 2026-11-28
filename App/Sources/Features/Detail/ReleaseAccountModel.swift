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

    /// The viewer's score as shown by the slider; `0` means «not rated».
    private(set) var ratingScore = 0
    /// The last score the service confirmed; `nil` means the release is not rated.
    private(set) var myRating: Int?
    /// The collection the release is in, when the service knows one.
    private(set) var collection: CollectionType?
    /// A collection mutation is in flight; the picker disables its rows while it runs.
    private(set) var isCollectionBusy = false

    @ObservationIgnored private let client: AniLibertyClient
    /// Session store; the token it returns is used locally and never kept on this type.
    @ObservationIgnored private let tokenStore: AuthTokenStoring
    @ObservationIgnored private var favoriteIDs: Set<Int> = []
    /// Debounce for the rating slider: one request after the viewer stops moving it.
    @ObservationIgnored private var ratingTask: Task<Void, Never>?

    init(
        releaseID: Int,
        client: AniLibertyClient,
        tokenStore: AuthTokenStoring
    ) {
        self.releaseID = releaseID
        self.client = client
        self.tokenStore = tokenStore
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
        do {
            let rating = try await client.releaseRating(releaseID: releaseID, token: token)
            guard !Task.isCancelled else { return }
            myRating = rating.score
            ratingScore = rating.score ?? 0
        } catch {
            guard !Task.isCancelled else { return }
            ratingMessage = Self.message(for: error)
            Self.logger
                .error("Rating state failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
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

    /// Whether the slider may be moved. Signed out, the block explains how to pair instead.
    var canRate: Bool {
        state != .signedOut
    }

    /// Moves the score by one point, clamped to `0...10`.
    ///
    /// The current value comes from the model, not from the view that sent the command, so two fast
    /// remote presses cannot both read the same stale score.
    func changeRating(by delta: Int) {
        setRatingScore(ratingScore + delta)
    }

    /// Moves the slider and schedules one request for when the viewer stops.
    ///
    /// - Parameter score: New score in `0...10`; `0` removes the rating.
    func setRatingScore(_ score: Int) {
        let clamped = min(max(score, 0), 10)
        guard clamped != ratingScore else { return }
        ratingScore = clamped
        ratingMessage = nil
        guard state != .signedOut else {
            ratingScore = myRating ?? 0
            ratingMessage = .signedOut
            return
        }
        scheduleRatingSubmission()
    }

    /// Debounces the slider: every move cancels the previous wait, so one request follows the last change.
    private func scheduleRatingSubmission() {
        ratingTask?.cancel()
        ratingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.submitRating()
        }
    }

    /// Sends the current score, unless it equals what the service already has.
    private func submitRating() async {
        guard state != .signedOut else {
            ratingScore = myRating ?? 0
            ratingMessage = .signedOut
            return
        }
        guard let token = try? await tokenStore.load(), !token.isEmpty else {
            state = .signedOut
            ratingScore = myRating ?? 0
            ratingMessage = .signedOut
            return
        }
        let score = ratingScore
        guard score != (myRating ?? 0) else { return }
        do {
            let rating: ReleaseRating = if score == 0 {
                try await client.removeRating(releaseID: releaseID, token: token)
            } else {
                try await client.rateRelease(score, releaseID: releaseID, token: token)
            }
            guard !Task.isCancelled else { return }
            myRating = rating.score
            if ratingScore == score {
                ratingScore = rating.score ?? 0
            }
            ratingMessage = nil
            Self.logger
                .info(
                    "Rating for release \(self.releaseID, privacy: .public) is now \(rating.score ?? 0, privacy: .public)"
                )
        } catch {
            guard !Task.isCancelled else { return }
            if ratingScore == score {
                ratingScore = myRating ?? 0
            }
            ratingMessage = Self.message(for: error)
            Self.logger.error("Rating failed: \(String(describing: AniLibertyError.mapped(error)), privacy: .public)")
        }
    }

    // MARK: Collection

    /// Whether the «В коллекцию» button may open the picker.
    var canEditCollection: Bool {
        state != .signedOut
    }

    /// Opens the collection picker, or explains why it cannot: signed out, nothing is sent.
    ///
    /// - Returns: `true` when the caller should present the picker.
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
    /// The change is optimistic: the button and the picker update immediately, and a failure restores
    /// the previous collection and returns the message the picker shows.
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
