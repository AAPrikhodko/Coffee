import Foundation

/// The user's answer to "Share in the feed?" (C138), kept per account.
///
/// Membership itself lives in Firestore (`publicProfiles/{uid}`); this
/// only remembers that the question was answered, so it is asked once
/// per account on this device. A reinstall asks again, which is fine:
/// the answer is cheap to repeat and the server state wins anyway.
public enum CommunitySharingDecision: String, Sendable {
    case shared
    case declined
}

public protocol CommunitySharingDecisionStore: Sendable {
    func decision(for userID: String) -> CommunitySharingDecision?
    func record(_ decision: CommunitySharingDecision, for userID: String)
    func reset(for userID: String)
}

public final class UserDefaultsCommunitySharingDecisionStore: CommunitySharingDecisionStore, @unchecked Sendable {

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static func key(_ userID: String) -> String {
        "community.sharing.decision.v1.\(userID)"
    }

    public func decision(for userID: String) -> CommunitySharingDecision? {
        defaults.string(forKey: Self.key(userID)).flatMap(CommunitySharingDecision.init(rawValue:))
    }

    public func record(_ decision: CommunitySharingDecision, for userID: String) {
        defaults.set(decision.rawValue, forKey: Self.key(userID))
    }

    public func reset(for userID: String) {
        defaults.removeObject(forKey: Self.key(userID))
    }
}

public final class InMemoryCommunitySharingDecisionStore: CommunitySharingDecisionStore, @unchecked Sendable {

    private let lock = NSLock()
    private var values: [String: CommunitySharingDecision]

    public init(_ values: [String: CommunitySharingDecision] = [:]) {
        self.values = values
    }

    public func decision(for userID: String) -> CommunitySharingDecision? {
        lock.withLock { values[userID] }
    }

    public func record(_ decision: CommunitySharingDecision, for userID: String) {
        lock.withLock { values[userID] = decision }
    }

    public func reset(for userID: String) {
        lock.withLock { values[userID] = nil }
    }
}
