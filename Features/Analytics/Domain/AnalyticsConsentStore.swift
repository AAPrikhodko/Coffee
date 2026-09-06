import Foundation

/// Persistence contract for the user's analytics answer.
///
/// `nil` means "never asked" and is distinct from `.denied` — the first
/// is a question we still owe the user, the second is an answer we must
/// honour. Losing that distinction would re-prompt people who already
/// said no.
public protocol AnalyticsConsentStore: Sendable {
    var decision: AnalyticsConsent? { get }
    func record(_ decision: AnalyticsConsent)
    func reset()
}

// MARK: - UserDefaults implementation

/// Production implementation — one string in UserDefaults.
///
/// Device-local rather than synced to the account, and rather than
/// stored in Firestore, for two reasons. A consent decision belongs to
/// the person on this device, not to a login, and a guest has no
/// account to attach it to anyway. It also has to be readable during
/// `CoffeeApp.init`, before any network or auth state exists, because
/// that is where analytics is switched on or left off.
public final class UserDefaultsAnalyticsConsentStore: AnalyticsConsentStore, @unchecked Sendable {

    private static let key = "analytics.consent.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var decision: AnalyticsConsent? {
        guard let raw = defaults.string(forKey: Self.key) else { return nil }
        return AnalyticsConsent(rawValue: raw)
    }

    public func record(_ decision: AnalyticsConsent) {
        defaults.set(decision.rawValue, forKey: Self.key)
    }

    public func reset() {
        defaults.removeObject(forKey: Self.key)
    }
}

// MARK: - In-memory implementation

/// Preview / unit-test store. Locked because consent is read on launch
/// and written from the UI, and tests exercise both without ceremony.
public final class InMemoryAnalyticsConsentStore: AnalyticsConsentStore, @unchecked Sendable {

    private let lock = NSLock()
    private var value: AnalyticsConsent?

    public init(decision: AnalyticsConsent? = nil) {
        self.value = decision
    }

    public var decision: AnalyticsConsent? {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    public func record(_ decision: AnalyticsConsent) {
        lock.lock(); defer { lock.unlock() }
        value = decision
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        value = nil
    }
}
