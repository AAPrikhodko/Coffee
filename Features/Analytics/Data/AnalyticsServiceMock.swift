import Foundation

/// Records every call for assertions.
public final class AnalyticsServiceMock: AnalyticsService, @unchecked Sendable {

    private let lock = NSLock()
    private var calls: [Bool] = []
    private var _events: [AnalyticsEvent] = []
    private var _screens: [AnalyticsScreen] = []
    private var _userIDs: [String?] = []
    private var _userProperties: [AnalyticsUserProperty: String?] = [:]

    public init() {}

    public func setCollectionEnabled(_ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        calls.append(enabled)
    }

    public func log(_ event: AnalyticsEvent) {
        lock.lock(); defer { lock.unlock() }
        _events.append(event)
    }

    public func logScreen(_ screen: AnalyticsScreen) {
        lock.lock(); defer { lock.unlock() }
        _screens.append(screen)
    }

    public func setUserID(_ userID: String?) {
        lock.lock(); defer { lock.unlock() }
        _userIDs.append(userID)
    }

    public func setUserProperty(_ value: String?, for property: AnalyticsUserProperty) {
        lock.lock(); defer { lock.unlock() }
        _userProperties[property] = .some(value)
    }

    public var collectionCalls: [Bool] {
        lock.lock(); defer { lock.unlock() }
        return calls
    }

    public var isCollectionEnabled: Bool? {
        lock.lock(); defer { lock.unlock() }
        return calls.last
    }

    public var events: [AnalyticsEvent] {
        lock.lock(); defer { lock.unlock() }
        return _events
    }

    public var screens: [AnalyticsScreen] {
        lock.lock(); defer { lock.unlock() }
        return _screens
    }

    public var userIDs: [String?] {
        lock.lock(); defer { lock.unlock() }
        return _userIDs
    }

    /// Last value set for `property`; outer `nil` = never set.
    public func userProperty(_ property: AnalyticsUserProperty) -> String?? {
        lock.lock(); defer { lock.unlock() }
        return _userProperties[property]
    }
}
