import Foundation

/// Records what it was told instead of talking to a vendor.
///
/// Every call is kept, not just the last one: the interesting bugs in a
/// consent gate are about ordering and duplication — collection briefly
/// enabled before a stored "no" is applied, say — and only the full
/// sequence shows those.
public final class AnalyticsServiceMock: AnalyticsService, @unchecked Sendable {

    private let lock = NSLock()
    private var calls: [Bool] = []

    public init() {}

    public func setCollectionEnabled(_ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        calls.append(enabled)
    }

    /// Every value passed to `setCollectionEnabled`, oldest first.
    public var collectionCalls: [Bool] {
        lock.lock(); defer { lock.unlock() }
        return calls
    }

    /// The state the vendor was last left in, or `nil` if never told.
    public var isCollectionEnabled: Bool? {
        lock.lock(); defer { lock.unlock() }
        return calls.last
    }
}
