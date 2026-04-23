import Foundation

/// Abstraction over `UNUserNotificationCenter`'s authorization API.
///
/// The wizard asks for the `[.alert, .badge, .sound]` trio. Richer push
/// options (critical alerts, time-sensitive) are out of scope for MVP.
public protocol NotificationPermissionService: AnyObject, Sendable {
    func currentStatus() async -> PermissionStatus

    /// Presents the system notifications authorization dialog when the
    /// current status is `.notDetermined`. Returns the resolved status.
    /// Does *not* open Settings — the caller handles that branch.
    func requestAlertsBadgeSound() async -> PermissionStatus
}
