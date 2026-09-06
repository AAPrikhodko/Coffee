import Foundation
import Observation

/// The single place that knows the user's analytics answer and keeps the
/// vendor in step with it.
///
/// Three surfaces need this and none of them should own it: app launch
/// applies the stored answer, the onboarding wizard collects a first
/// answer, and Settings lets the user change their mind. Giving each of
/// them a store and a service would mean three chances to write one and
/// forget the other, so they all get this instead.
///
/// It lives in Domain, not Presentation, despite being `@Observable` —
/// it is app-lifetime state owned by `ServiceContainer`, and it is read
/// during `CoffeeApp.init` before any view exists.
@MainActor
@Observable
public final class AnalyticsConsentCoordinator {

    private let store: any AnalyticsConsentStore
    private let service: any AnalyticsService

    /// Whether the user's region requires asking before collecting.
    /// Resolved once at construction: the device Region setting cannot
    /// change while the process is alive without iOS restarting the app.
    public let requiresExplicitConsent: Bool

    /// What the user answered, or `nil` if they have not been asked.
    public private(set) var decision: AnalyticsConsent?

    public init(
        store: any AnalyticsConsentStore,
        service: any AnalyticsService,
        regionCode: String? = Locale.current.region?.identifier
    ) {
        self.store = store
        self.service = service
        self.requiresExplicitConsent = AnalyticsConsentPolicy
            .requiresExplicitConsent(regionCode: regionCode)
        self.decision = store.decision
    }

    // MARK: - Derived

    /// Whether analytics is running. Settable so Settings can bind a
    /// `Toggle` straight to it — flipping the switch is exactly a
    /// recorded decision, and routing it through here means the vendor
    /// can never drift from what was stored.
    public var isCollectionEnabled: Bool {
        get {
            AnalyticsConsentPolicy.isCollectionEnabled(
                decision: decision,
                requiresExplicitConsent: requiresExplicitConsent
            )
        }
        set {
            record(newValue ? .granted : .denied)
        }
    }

    /// Whether the onboarding wizard should include the consent step.
    public var needsPrompt: Bool {
        AnalyticsConsentPolicy.shouldPrompt(
            decision: decision,
            requiresExplicitConsent: requiresExplicitConsent
        )
    }

    // MARK: - Intents

    /// Pushes the current state into the vendor. Called once per launch
    /// so the SDK's own persisted flag never becomes the source of
    /// truth — ours is.
    public func applyStoredDecision() {
        service.setCollectionEnabled(isCollectionEnabled)
    }

    /// Stores an answer and applies it immediately.
    public func record(_ decision: AnalyticsConsent) {
        self.decision = decision
        store.record(decision)
        service.setCollectionEnabled(isCollectionEnabled)
    }

    #if DEBUG
    /// Forgets the answer so the wizard step can be exercised again.
    public func resetForDebug() {
        decision = nil
        store.reset()
        service.setCollectionEnabled(isCollectionEnabled)
    }
    #endif
}
