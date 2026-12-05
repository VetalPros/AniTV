import AniLibertyKit
import Foundation
import Observation
import os

/// Owns the release-detail request and the derived facts the screen needs (playable episode,
/// readable synopsis, playback gating, the summary line).
@MainActor
@Observable
final class ReleaseDetailViewModel {
    enum State {
        case idle
        case loading
        case loaded(Release)
        case failed(AniLibertyError)
    }

    private static let logger = Logger(subsystem: "tv.anitv.client", category: "Detail")

    let route: ReleaseRoute
    /// Favourites, rating and collection for this release.
    let account: ReleaseAccountModel
    private(set) var state: State = .idle

    /// Position the viewer stopped at, when it is worth resuming. `nil` means the screen offers only
    /// «Смотреть».
    private(set) var resumeProgress: PlaybackProgress?
    /// First playable episode after the furthest episode watched to the end, when there is one.
    ///
    /// «Смотреть» leads here instead of the first episode, so finishing an episode and leaving the
    /// page does not offer to start the whole release over. `nil` means the previous behaviour:
    /// «Смотреть» opens the first playable episode.
    private(set) var continuationEpisode: Episode?
    /// Progress of the episodes that were watched, keyed by episode id.
    private(set) var episodeProgress: [UUID: PlaybackProgress] = [:]

    @ObservationIgnored private let client: AniLibertyClient
    @ObservationIgnored private let progressStore: PlaybackProgressStoring

    init(
        route: ReleaseRoute,
        client: AniLibertyClient = AniLibertyClient(),
        progressStore: PlaybackProgressStoring = PlaybackProgressStore(),
        tokenStore: AuthTokenStoring = AuthTokenStoreFactory.make()
    ) {
        self.route = route
        self.client = client
        self.progressStore = progressStore
        account = ReleaseAccountModel(releaseID: route.id, client: client, tokenStore: tokenStore)
    }

    // MARK: Derived presentation

    var release: Release? {
        if case let .loaded(release) = state {
            return release
        }
        return nil
    }

    /// Title to show while the request is still in flight: the route snapshot keeps the hero
    /// populated instead of flashing an empty screen.
    var title: String {
        release?.title ?? route.title
    }

    var originalTitle: String? {
        release?.originalTitle
    }

    var subtitle: String {
        release?.subtitle ?? route.subtitle
    }

    var posterURL: URL? {
        release?.posterURL ?? route.posterURL
    }

    /// Episode the play button drives: the episode after the furthest one watched to the end, or the
    /// first playable episode when that is the whole release.
    var playableEpisode: Episode? {
        continuationEpisode ?? release?.episodes.first { StreamResolver.preferredSource(for: $0) != nil }
    }

    /// Playback is offered only when the release is playable *and* a stream can be built.
    var isPlayable: Bool {
        (release?.isPlayable ?? false) && playableEpisode != nil
    }

    var primaryPlaybackRequest: PlaybackRequest? {
        guard let episode = playableEpisode else { return nil }
        return playbackRequest(for: episode)
    }

    /// `nil` when the episode has no usable stream, which the UI renders as a disabled row.
    ///
    /// - Parameters:
    ///   - episode: Episode to play.
    ///   - startAt: Position to start at, or `nil` for the beginning.
    func playbackRequest(for episode: Episode, startAt: TimeInterval? = nil) -> PlaybackRequest? {
        guard let release, let source = StreamResolver.preferredSource(for: episode) else {
            return nil
        }
        return PlaybackRequest(
            id: episode.id,
            releaseAlias: release.alias,
            releaseTitle: release.title,
            episodeTitle: episode.displayTitle,
            episode: episode,
            source: source,
            startAt: startAt,
            episodes: playableEpisodes,
            info: PlaybackInfo(release: release)
        )
    }

    /// Episodes of this release that can actually be played, in broadcast order.
    ///
    /// The player builds its previous/next controls and its autoplay target from this list, so an
    /// announced episode without a playlist must not appear in it.
    var playableEpisodes: [Episode] {
        episodes.filter { StreamResolver.preferredSource(for: $0) != nil }
    }

    /// Episode that follows `episode` in the release and can be played, if any.
    private func nextPlayableEpisode(after episode: Episode) -> Episode? {
        guard let episodes = release?.episodes,
              let index = episodes.firstIndex(where: { $0.id == episode.id })
        else {
            return nil
        }
        return episodes[(index + 1)...].first { StreamResolver.preferredSource(for: $0) != nil }
    }

    /// Episode the panel should start on: the one «Продолжить» would resume, otherwise the first playable.
    ///
    /// A UI test can ask for the episode it needs to see (see `PlayerTestOverrides`): one that actually has an
    /// opening, one whose ending runs into the end of the file, one with an episode on either side, or the
    /// last one. Which episodes carry those properties is a property of the release, not of the player.
    var pickerInitialEpisodeID: UUID? {
        if PlayerTestOverrides.picksLastEpisode(), let last = playableEpisodes.last {
            return last.id
        }
        let middle = PlayerTestOverrides.picksEpisodeWithNeighbors()
            ? playableEpisodes.dropFirst().dropLast().first
            : nil
        if let middle {
            return middle.id
        }
        let shortEnding = PlayerTestOverrides.picksEpisodeWithShortEnding()
            ? episodes.first(where: { isShortEnding($0) })
            : nil
        if let shortEnding {
            return shortEnding.id
        }
        let openingEpisode = PlayerTestOverrides.picksEpisodeWithOpening()
            ? episodes.first(where: {
                StreamResolver.preferredSource(for: $0) != nil
                    && TimecodeResolver.timecodes(for: $0).contains { $0.kind == .opening }
            })
            : nil
        if let openingEpisode {
            return openingEpisode.id
        }
        // The panel is opened by «Смотреть», so it starts on what that button plays. A real pause is
        // reached through «Продолжить», which opens the player directly.
        return continuationEpisode?.id ?? resumeEpisodeID ?? playableEpisode?.id
    }

    /// Whether this episode's ending runs into the end of the file and another episode follows.
    private func isShortEnding(_ episode: Episode) -> Bool {
        guard StreamResolver.preferredSource(for: episode) != nil,
              let duration = episode.duration,
              let ending = TimecodeResolver.timecodes(for: episode).first(where: { $0.kind == .ending })
        else {
            return false
        }
        return duration - ending.end <= EndingOfferResolver.tailThreshold
            && nextPlayableEpisode(after: episode) != nil
    }

    /// The remembered episode played from the remembered position, or `nil` when there is nothing
    /// worth resuming.
    var resumeRequest: PlaybackRequest? {
        guard let resumeProgress,
              let episode = episode(for: resumeProgress)
        else {
            return nil
        }
        return playbackRequest(for: episode, startAt: resumeProgress.position)
    }

    /// Identifier of the episode «Продолжить» would open, for the panel's highlighted card.
    var resumeEpisodeID: UUID? {
        resumeProgress.flatMap(episode(for:))?.id
    }

    /// Asks the store again — used when the player closes, so the screen reflects the positions that
    /// were just saved instead of the ones it was opened with.
    func refreshResumeProgress() async {
        await loadProgress()
    }

    /// Progress of one episode, used by the cards of the episode panel.
    ///
    /// - Parameter episodeID: Episode to look up.
    /// - Returns: The stored record, or `nil` when that episode was never played.
    func progress(for episodeID: UUID) -> PlaybackProgress? {
        episodeProgress[episodeID]
    }

    /// Fraction of the episode that was watched, `nil` when nothing is stored or the duration is unknown.
    ///
    /// - Parameter episodeID: Episode to look up.
    /// - Returns: A value in `0...1`.
    func watchedFraction(for episodeID: UUID) -> Double? {
        guard let progress = episodeProgress[episodeID],
              let duration = progress.duration,
              duration > 0
        else {
            return nil
        }
        return min(max(progress.position / duration, 0), 1)
    }

    // MARK: Summary line

    /// Parts of the one-line summary under the title: available episodes, their total length and the
    /// announced average episode length.
    ///
    /// This describes the release, not the viewer: the first number is how many episodes the service
    /// exposes, the second how many it announces. A part with no data behind it is left out entirely
    /// instead of becoming a dash.
    var metaSummaryParts: [String] {
        guard let release else { return [] }
        var parts: [String] = []

        let available = release.episodes
        if !available.isEmpty {
            let total = release.episodesTotal ?? available.count
            parts.append(
                String(format: String(localized: "detail.meta.episodes"), Int64(available.count), Int64(total))
            )
            if let seconds = availableViewingSeconds(
                available,
                averageMinutes: release.averageDurationOfEpisode
            ) {
                let totalMinutes = Int(seconds / 60)
                let hours = totalMinutes / 60
                let minutes = totalMinutes % 60
                if hours > 0 {
                    parts.append(
                        String(format: String(localized: "detail.meta.watchHours"), Int64(hours), Int64(minutes))
                    )
                } else if totalMinutes > 0 {
                    parts.append(
                        String(format: String(localized: "detail.meta.watchMinutes"), Int64(totalMinutes))
                    )
                }
            }
        }

        if let perEpisode = release.averageDurationOfEpisode, perEpisode > 0 {
            parts.append(
                String(format: String(localized: "detail.meta.perEpisode"), Int64(perEpisode))
            )
        }
        return parts
    }

    /// Total length of the episodes the detail endpoint exposes.
    ///
    /// Sums their own durations; when none are published, multiplies the announced average by the
    /// number of episodes. Partial duration data is still better than no number, and a release with
    /// neither gets no time part at all.
    private func availableViewingSeconds(_ available: [Episode], averageMinutes: Int?) -> Double? {
        let durations = available.compactMap(\.duration).filter { $0 > 0 }
        if durations.count == available.count, !durations.isEmpty {
            return durations.reduce(0, +)
        }
        if let averageMinutes, averageMinutes > 0 {
            return Double(available.count * averageMinutes * 60)
        }
        return durations.isEmpty ? nil : durations.reduce(0, +)
    }

    /// Genres as one line, the way the site draws them under the title.
    var genreLine: String {
        genres.compactMap(\.name).joined(separator: " · ")
    }

    private func loadProgress() async {
        let alias = route.alias
        let seeded = DetailTestOverrides.records(for: release)
        let stored: PlaybackProgress? = if DetailTestOverrides.isRequested() {
            // A UI test asked for a deterministic watch state; the shipped store fixtures are not
            // bound to real episode ids and must not leak into the answer.
            seeded
                .filter(\.isResumable)
                .max { $0.updatedAt < $1.updatedAt }
        } else {
            await progressStore.resumableProgress(forReleaseAlias: alias)
        }
        guard !Task.isCancelled else { return }

        var perEpisode: [UUID: PlaybackProgress] = [:]
        for episode in episodes {
            if let progress = await progressStore.progress(forReleaseAlias: alias, episodeID: episode.id) {
                perEpisode[episode.id] = progress
            }
        }
        for record in seeded {
            perEpisode[record.episodeID] = record
        }
        guard !Task.isCancelled else { return }
        episodeProgress = perEpisode
        continuationEpisode = continuationEpisode(for: perEpisode)
        resumeProgress = resumeTarget(stored, records: perEpisode)
    }

    /// Plain text for the synopsis: the API ships `\r\n` pairs that SwiftUI would otherwise honour.
    var synopsis: String {
        (release?.description ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Episodes of the loaded release, empty until it arrives.
    var episodes: [Episode] {
        release?.episodes ?? []
    }

    var genres: [Genre] {
        release?.genres ?? []
    }

    /// Whether the viewer asked for the full synopsis. Whether the text *can* be collapsed is a
    /// rendering question and is measured by the view, not guessed from a character count here.
    private(set) var isDescriptionExpanded = false

    func toggleDescriptionExpanded() {
        isDescriptionExpanded.toggle()
    }

    // MARK: Loading

    func loadIfNeeded() async {
        guard case .idle = state else { return }
        await load()
    }

    func reload() async {
        await load()
    }

    private func load() async {
        state = .loading
        // The account calls need only the route id, so they run beside the release request instead
        // of making the viewer wait for a second round trip after the hero appears.
        async let accountLoad: Void = account.load()
        do {
            let release = try await client.release(idOrAlias: route.alias)
            if !Task.isCancelled {
                state = .loaded(release)
                await loadProgress()
                Self.logger.info(
                    "Loaded release \(release.alias, privacy: .public) with \(release.episodes.count, privacy: .public) episodes"
                )
            }
        } catch {
            if !Task.isCancelled {
                let mapped = AniLibertyError.mapped(error)
                Self.logger.error("Release detail failed: \(String(describing: mapped), privacy: .public)")
                state = .failed(mapped)
            }
        }
        await accountLoad
    }
}
