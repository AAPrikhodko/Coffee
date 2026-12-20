import Foundation

/// C146a: in-memory device registry for previews and tests.
public actor PushDeviceServiceMock: PushDeviceService {
    public private(set) var saved: [String: Set<String>] = [:]
    private let token: String?

    public init(token: String? = "token-1") {
        self.token = token
    }

    public func currentToken() async -> String? { token }

    public func save(token: String, for userID: String) async throws {
        saved[userID, default: []].insert(token)
    }

    public func remove(token: String, for userID: String) async throws {
        saved[userID]?.remove(token)
    }

    public func tokens(for userID: String) -> Set<String> { saved[userID] ?? [] }
}

public final class InMemoryPushPreferenceStore: PushPreferenceStore, @unchecked Sendable {
    private var values: [String: Bool] = [:]
    private let lock = NSLock()

    public init() {}

    public func wantsCheersPushes(for userID: String) -> Bool? {
        lock.withLock { values[userID] }
    }

    public func setWantsCheersPushes(_ wants: Bool, for userID: String) {
        lock.withLock { values[userID] = wants }
    }
}

/// Per account on this device.
public final class UserDefaultsPushPreferenceStore: PushPreferenceStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ userID: String) -> String { "push.cheers.\(userID)" }

    public func wantsCheersPushes(for userID: String) -> Bool? {
        defaults.object(forKey: key(userID)) as? Bool
    }

    public func setWantsCheersPushes(_ wants: Bool, for userID: String) {
        defaults.set(wants, forKey: key(userID))
    }
}
