import Foundation
import FirebaseAnalytics

/// Production `AnalyticsService` — a thin pass-through to Firebase.
///
/// The build ships `FIREBASE_ANALYTICS_COLLECTION_ENABLED = NO`, so the
/// SDK starts idle and stays that way until this type says otherwise.
/// That plist flag is the load-bearing half of the consent gate: calling
/// `setAnalyticsCollectionEnabled(false)` from code cannot undo the
/// `first_open` and session events the SDK would already have queued on
/// a first launch, because it runs after `FirebaseApp.configure()`.
public final class FirebaseAnalyticsService: AnalyticsService, @unchecked Sendable {

    public init() {}

    public func setCollectionEnabled(_ enabled: Bool) {
        Analytics.setAnalyticsCollectionEnabled(enabled)
    }
}
