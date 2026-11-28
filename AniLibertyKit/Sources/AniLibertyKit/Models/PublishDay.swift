import Foundation

/// Day of the week a release airs, as the `publish_day` object reports it.
///
/// `value` follows ISO-8601 (`1` is Monday … `7` is Sunday), and `description` is the
/// service-localised Russian name («Суббота»), ready to show as-is. Either side may be
/// missing, so the UI has to fall back to the other one, or to nothing at all.
public struct PublishDay: Sendable, Equatable, Decodable {
    /// Weekday number, `1` (Monday) through `7` (Sunday), when known.
    public let value: Int?
    /// Localised Russian label, for example `"Суббота"`.
    public let description: String?
}
