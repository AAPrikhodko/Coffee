import Foundation
import UserNotifications

/// Production `NotificationPermissionService` backed by
/// `UNUserNotificationCenter`. The center already exposes an async API,
/// so this service is a thin adapter that normalises status codes.
public final class LiveNotificationPermissionService: NotificationPermissionService {

    private let center: UNUserNotificationCenter

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    public func currentStatus() async -> PermissionStatus {
        let settings = await center.notificationSettings()
        return Self.map(settings.authorizationStatus)
    }

    public func requestAlertsBadgeSound() async -> PermissionStatus {
        // Short-circuit when iOS already has a decision — `requestAuthorization`
        // happily returns `true` / `false` in those states, but it does
        // not re-surface the dialog, so we would still need to branch on
        // the status. Doing it here keeps the API contract explicit.
        let existing = await currentStatus()
        guard existing.canRequest else { return existing }

        do {
            _ = try await center.requestAuthorization(options: [.alert, .badge, .sound])
        } catch {
            // Rare — typically infrastructure-level errors. Fall through
            // to reading the resolved status below rather than guessing.
        }
        return await currentStatus()
    }

    static func map(_ status: UNAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined:          return .notDetermined
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied:                 return .denied
        @unknown default:             return .denied
        }
    }
}
