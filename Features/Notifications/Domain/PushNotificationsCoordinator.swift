import Foundation
import Observation

/// C146a: the "Want to try" pushes for one account on this device.
///
/// Asked once, right after the person starts sharing in the feed —
/// the moment the push makes sense — and then switched in Settings.
/// No daily reminders (decided 2026-12-16).
@Observable
@MainActor
public final class PushNotificationsCoordinator {

    /// On in the app and allowed by iOS.
    public private(set) var isEnabled = false
    /// The person said yes here but iOS says no: the switch sends
    /// them to Settings.
    public private(set) var isBlockedBySystem = false
    public private(set) var isWorking = false

    private let userID: String
    private let permission: any NotificationPermissionService
    private let devices: any PushDeviceService
    private let store: any PushPreferenceStore
    /// The token saved for this account, so it can be taken back.
    private var savedToken: String?

    public init(
        userID: String,
        permission: any NotificationPermissionService,
        devices: any PushDeviceService,
        store: any PushPreferenceStore
    ) {
        self.userID = userID
        self.permission = permission
        self.devices = devices
        self.store = store
    }

    /// On launch: refreshes the switch and re-saves the token, which
    /// FCM may have rotated since the last run.
    public func start() async {
        guard store.wantsCheersPushes(for: userID) == true else { return }
        let status = await permission.currentStatus()
        isBlockedBySystem = status != .granted
        isEnabled = status == .granted
        if isEnabled { await saveToken() }
    }

    /// Right after the person starts sharing. Asks only the first time.
    public func offerAfterJoining() async {
        guard store.wantsCheersPushes(for: userID) == nil else { return }
        await enable()
    }

    public func enable() async {
        isWorking = true
        defer { isWorking = false }
        let status = await permission.requestAlertsBadgeSound()
        store.setWantsCheersPushes(status == .granted, for: userID)
        isBlockedBySystem = status != .granted
        isEnabled = status == .granted
        if isEnabled { await saveToken() }
    }

    public func disable() async {
        isWorking = true
        defer { isWorking = false }
        store.setWantsCheersPushes(false, for: userID)
        isEnabled = false
        isBlockedBySystem = false
        await removeToken()
    }

    /// Before signing out: the next person on this phone must not get
    /// this account's pushes. The preference stays for next sign-in.
    public func forgetDevice() async {
        await removeToken()
    }

    private func saveToken() async {
        guard let token = await devices.currentToken() else { return }
        do {
            try await devices.save(token: token, for: userID)
            savedToken = token
        } catch {
            // Retried on the next launch.
        }
    }

    private func removeToken() async {
        let token: String?
        if let savedToken {
            token = savedToken
        } else {
            token = await devices.currentToken()
        }
        guard let token else { return }
        try? await devices.remove(token: token, for: userID)
        savedToken = nil
    }
}
