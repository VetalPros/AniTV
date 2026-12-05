import AniLibertyKit
import Foundation

/// One record requested by the detail launch argument, before it is bound to a release episode.
private struct DetailProgressRequest {
    enum Target {
        case ordinal(Int)
        case last
    }

    let target: Target
    let position: Double
    let duration: Double
    let isFinished: Bool
    /// Offset from "now"; the probe only needs a stable order between the records.
    let age: TimeInterval
}

/// Deterministic watch state for the detail screen's continuation rules (`-uiTestingDetailProgress`).
///
/// A UI test cannot write the app's `UserDefaults` from its own process, and the shipped library
/// fixtures use synthetic episode ids the service does not publish. These overrides are translated to
/// real episodes of whatever release the test opens, so the view model can be exercised without
/// touching the viewer's store. Nothing is written to `UserDefaults`; the override lives only in the
/// memory of the screen that was opened with the argument.
///
/// Shape of the argument: `finished:<ordinal|last>` and `paused:<ordinal>:<position>:<duration>`,
/// joined with `;`, e.g. `paused:2:900:1420;finished:3`.
enum DetailTestOverrides {
    /// Launch argument that supplies the watch state.
    static let progressArgument = "-uiTestingDetailProgress"
    /// Launch argument that draws the hidden decision probe.
    static let probeArgument = "-uiTestingDetailProbe"

    /// Whether the test asked for a seeded watch state.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the progress argument is present.
    static func isRequested(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        value(of: progressArgument, in: arguments) != nil
    }

    /// Whether the test asked for the hidden probe.
    ///
    /// - Parameter arguments: Process arguments; injectable for tests.
    /// - Returns: `true` when the probe argument is present.
    static func exposesProbe(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(probeArgument)
    }

    /// Records bound to the real episodes of `release`.
    ///
    /// - Parameters:
    ///   - release: Release the screen loaded, or `nil` while it is still in flight.
    ///   - arguments: Process arguments; injectable for tests.
    /// - Returns: One record per requested ordinal the release actually publishes.
    static func records(
        for release: Release?,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> [PlaybackProgress] {
        guard let release,
              let spec = value(of: progressArgument, in: arguments)
        else {
            return []
        }
        return requests(from: spec).compactMap { request in
            guard let episode = episode(for: request.target, in: release) else {
                return nil
            }
            return PlaybackProgress(
                releaseAlias: release.alias,
                episodeID: episode.id,
                position: request.position,
                duration: request.duration,
                updatedAt: .now.addingTimeInterval(request.age),
                releaseTitle: release.title,
                posterURL: release.posterURL,
                episodeOrdinal: episode.ordinal,
                isFinished: request.isFinished
            )
        }
    }

    /// Parses `finished:3`, `finished:last`, `finished:3:newer` and `paused:2:900:1420`, separated by `;`.
    private static func requests(from spec: String) -> [DetailProgressRequest] {
        spec.split(separator: ";").compactMap { part in
            let fields = part.split(separator: ":")
            guard let kind = fields.first else {
                return nil
            }
            switch kind {
            case "finished":
                guard fields.count == 2 || fields.count == 3 else {
                    return nil
                }
                let target = fields[1] == "last" ? DetailProgressRequest.Target.last : Int(fields[1])
                    .map(DetailProgressRequest.Target.ordinal)
                guard let target else {
                    return nil
                }
                // By default the finished episode is history; `newer` makes it what happened last,
                // which is the shape the owner's television had (skip-endings wrote it after a pause).
                let newer = fields.count == 3 && fields[2] == "newer"
                return DetailProgressRequest(
                    target: target,
                    position: 1440,
                    duration: 1440,
                    isFinished: true,
                    age: newer ? 60 : -60
                )
            case "paused":
                guard fields.count == 4,
                      let ordinal = Int(fields[1]),
                      let position = Double(fields[2]),
                      let duration = Double(fields[3])
                else {
                    return nil
                }
                return DetailProgressRequest(
                    target: .ordinal(ordinal),
                    position: position,
                    duration: duration,
                    isFinished: false,
                    age: 0
                )
            default:
                return nil
            }
        }
    }

    /// The release episode a request names.
    private static func episode(for target: DetailProgressRequest.Target, in release: Release) -> Episode? {
        switch target {
        case let .ordinal(ordinal):
            release.episodes.first { $0.ordinal == ordinal }
        case .last:
            release.episodes.last
        }
    }

    /// The value after `flag`, or `nil` when the flag is absent or has no value.
    private static func value(of flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              arguments.index(after: index) < arguments.endIndex
        else {
            return nil
        }
        return arguments[arguments.index(after: index)]
    }
}
