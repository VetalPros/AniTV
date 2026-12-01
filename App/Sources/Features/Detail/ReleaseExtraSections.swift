import AniLibertyKit
import Observation
import os
import SwiftUI

/// The three extras of the release page, as one block: «Работа над релизом», «Коллекции» and «Связанные
/// релизы», in that order — the counters arrive with the release, and the franchise, the only one that costs a
/// request, closes the page.
///
/// The staff list and the collection counters come inline with the release, so they cost nothing. The
/// franchise does not: it is fetched once, lazily, when this view appears. A failure of that one request
/// never touches the page — the related block simply does not appear, exactly like a release that has no
/// franchise at all.
///
/// The page host owns navigation, so choosing another part is reported through ``onSelect``; the host is
/// expected to push the picked release.
struct ReleaseExtraSections: View {
    let release: Release
    /// Opens a related release; the host screen decides how.
    let onSelect: (Release) -> Void

    @State private var model = ReleaseExtrasModel()
    @ObservationIgnored private let client: AniLibertyClient

    /// - Parameters:
    ///   - release: The loaded release of the page.
    ///   - client: API client; injectable for previews and tests.
    ///   - onSelect: Called with the part the viewer picked in the related rail.
    init(
        release: Release,
        client: AniLibertyClient = AniLibertyClient(),
        onSelect: @escaping (Release) -> Void
    ) {
        self.release = release
        self.client = client
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 48) {
            if !release.members.isEmpty {
                StaffSection(members: release.members)
            }
            if hasCollectionCounters {
                CollectionsSection(release: release)
            }
            if let franchise = model.franchise {
                RelatedReleasesSection(
                    franchise: franchise,
                    currentReleaseID: release.id,
                    onSelect: onSelect
                )
            }
        }
        .task(id: release.id) {
            await model.load(releaseID: release.id, using: client)
        }
    }

    /// The collections block exists only when the payload carried at least one counter: six dashes
    /// would be a lie dressed as data.
    private var hasCollectionCounters: Bool {
        release.plannedCollectionCount != nil
            || release.watchingCollectionCount != nil
            || release.watchedCollectionCount != nil
            || release.postponedCollectionCount != nil
            || release.abandonedCollectionCount != nil
            || release.favoritesCount != nil
    }
}

/// Loads the franchise of one release once and keeps it for the lifetime of the page.
///
/// The service answers `cache-control: no-cache, private` for franchises too (measured 2026-12-01), so
/// there is nothing a revalidation could save; the screen therefore asks once and remembers the answer —
/// including "this release has no franchise" and "the request failed" — instead of retrying on every
/// re-appearance of the view.
@MainActor
@Observable
final class ReleaseExtrasModel {
    private static let logger = Logger(subsystem: "tv.anitv.client", category: "DetailExtras")

    /// Franchise to draw, or `nil` when there is none, it has a single part, or the request failed.
    private(set) var franchise: Franchise?
    /// Release whose franchise was already asked for; stops a second request on re-appearance.
    @ObservationIgnored private var loadedReleaseID: Int?
    @ObservationIgnored private var isLoading = false

    /// Fetches the franchise of `releaseID`, unless it was already asked for.
    ///
    /// - Parameters:
    ///   - releaseID: Numeric identifier of the release on the page.
    ///   - client: API client to ask.
    func load(releaseID: Int, using client: AniLibertyClient) async {
        guard loadedReleaseID != releaseID, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let franchises = try await client.franchise(forRelease: releaseID)
            guard !Task.isCancelled else { return }
            loadedReleaseID = releaseID
            // A release can belong to several franchises; the rail wants the one with parts to walk.
            franchise = franchises.first { $0.hasSeveralParts }
        } catch {
            guard !Task.isCancelled else { return }
            // The block is decoration: a failed request hides it and leaves the page intact.
            loadedReleaseID = releaseID
            franchise = nil
            Self.logger.debug(
                "Franchise request failed for release \(releaseID, privacy: .public): \(String(describing: error), privacy: .public)"
            )
        }
    }
}
