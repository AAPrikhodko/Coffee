import FirebaseFirestore
import FirebaseMessaging
import UIKit

/// C146a: FCM token of this device, saved under the account.
public final class FirebasePushDeviceService: PushDeviceService {
    private let db: Firestore

    public init(db: Firestore = .firestore()) {
        self.db = db
    }

    public func currentToken() async -> String? {
        await MainActor.run { UIApplication.shared.registerForRemoteNotifications() }
        // FCM refuses a token until APNs has given the device one
        // (`PushAppDelegate` hands it over); that takes a moment.
        for _ in 0..<20 {
            if Messaging.messaging().apnsToken != nil { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard Messaging.messaging().apnsToken != nil else { return nil }
        return try? await Messaging.messaging().token()
    }

    public func save(token: String, for userID: String) async throws {
        try await document(token, userID).setData([
            "platform": "ios",
            "updatedAt": FieldValue.serverTimestamp(),
        ])
    }

    public func remove(token: String, for userID: String) async throws {
        try await document(token, userID).delete()
    }

    private func document(_ token: String, _ userID: String) -> DocumentReference {
        db.collection("users").document(userID).collection("devices").document(token)
    }
}

/// C146a: hands the APNs token to FCM and shows pushes that arrive
/// while the app is open.
final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tapped "Want to try" push opens its post.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard info["kind"] as? String == "cheers", let postID = info["postID"] as? String else { return }
        await MainActor.run { PushRouter.shared.pendingPostID = postID }
    }
}
