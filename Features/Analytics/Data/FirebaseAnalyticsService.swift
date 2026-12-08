import Foundation
import FirebaseAnalytics

/// Live `AnalyticsService` on top of Google Analytics for Firebase.
public final class FirebaseAnalyticsService: AnalyticsService, @unchecked Sendable {

    public init() {}

    public func setCollectionEnabled(_ enabled: Bool) {
        Analytics.setAnalyticsCollectionEnabled(enabled)
    }

    public func log(_ event: AnalyticsEvent) {
        let params = event.parameters.mapValues(\.rawValue)
        Analytics.logEvent(event.name, parameters: params.isEmpty ? nil : params)
    }

    public func logScreen(_ screen: AnalyticsScreen) {
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screen.rawValue,
            AnalyticsParameterScreenClass: screen.rawValue,
        ])
    }

    public func setUserID(_ userID: String?) {
        Analytics.setUserID(userID)
    }

    public func setUserProperty(_ value: String?, for property: AnalyticsUserProperty) {
        Analytics.setUserProperty(value.map { String($0.prefix(36)) }, forName: property.rawValue)
    }
}
