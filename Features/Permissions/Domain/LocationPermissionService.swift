import Foundation

/// Abstraction over CoreLocation's authorization API.
///
/// The wizard only ever asks for `When in Use` — that is all the recording
/// flow needs (one-shot location when the user adds a record). `Always`
/// is not requested because we do not run background location updates.
public protocol LocationPermissionService: AnyObject, Sendable {
    /// Current authorization status, normalised to `PermissionStatus`.
    func currentStatus() async -> PermissionStatus

    /// Presents the system `When in Use` authorization dialog if the
    /// current status is `.notDetermined`. Returns the resolved status
    /// (either the user's choice or the current state if already
    /// determined). Does *not* open Settings for denied states — the
    /// caller is responsible for that UX branch.
    func requestWhenInUse() async -> PermissionStatus
}
