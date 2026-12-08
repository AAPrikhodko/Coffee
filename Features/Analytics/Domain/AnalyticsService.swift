import Foundation

/// Product analytics sink (Phase 9 / C103 consent, C103c events).
///
/// Collection is gated by `AnalyticsConsentCoordinator` through
/// `setCollectionEnabled(_:)`; while it is off, Firebase drops events
/// on the floor, so callers log unconditionally and never check
/// consent themselves.
///
/// What is never sent: names, emails, notes, place names, addresses
/// or coordinates. Events carry catalogue ids, ISO codes and coarse
/// flags only — see `AnalyticsEvent`.
public protocol AnalyticsService: Sendable {
    func setCollectionEnabled(_ enabled: Bool)
    func log(_ event: AnalyticsEvent)
    func logScreen(_ screen: AnalyticsScreen)
    /// Pseudonymous account link (Firebase UID), `nil` on sign-out.
    func setUserID(_ userID: String?)
    func setUserProperty(_ value: String?, for property: AnalyticsUserProperty)
}

/// Swallows everything. Default for view models built outside the
/// live container (previews, tests that don't assert analytics).
public struct NoopAnalyticsService: AnalyticsService {
    public init() {}
    public func setCollectionEnabled(_ enabled: Bool) {}
    public func log(_ event: AnalyticsEvent) {}
    public func logScreen(_ screen: AnalyticsScreen) {}
    public func setUserID(_ userID: String?) {}
    public func setUserProperty(_ value: String?, for property: AnalyticsUserProperty) {}
}
