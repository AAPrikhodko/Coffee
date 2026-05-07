import Foundation

/// In-memory `UserProfileService` used by previews, unit tests, and the UI
/// layer until the Firestore-backed implementation lands in Phase 2.
///
/// Supports:
/// - Seeding profiles at init (useful for preview states).
/// - Scripted success / delayed-success / failure scenarios.
/// - Per-user change streams for router observation tests.
public actor UserProfileServiceMock: UserProfileService {

    // MARK: - Scenarios

    public enum Scenario: Sendable, Equatable {
        case success
        case delayedSuccess(delay: Duration)
        case failure(UserProfileError)
    }

    public enum Method: Sendable, Hashable {
        case load, save
    }

    // MARK: - State

    private var profiles: [String: UserProfile]
    private var defaultScenario: Scenario
    private var overrides: [Method: Scenario]

    private var streams: [String: [UUID: AsyncStream<UserProfile?>.Continuation]] = [:]

    // MARK: - Init

    public init(
        seeded: [UserProfile] = [],
        defaultScenario: Scenario = .success,
        overrides: [Method: Scenario] = [:]
    ) {
        self.profiles = Dictionary(uniqueKeysWithValues: seeded.map { ($0.userID, $0) })
        self.defaultScenario = defaultScenario
        self.overrides = overrides
    }

    // MARK: - Scenario control

    public func register(scenario: Scenario, for method: Method) {
        overrides[method] = scenario
    }

    public func setDefaultScenario(_ scenario: Scenario) {
        defaultScenario = scenario
    }

    public func clearOverrides() {
        overrides.removeAll()
    }

    // MARK: - UserProfileService

    public func loadProfile(for userID: String) async throws -> UserProfile? {
        try await apply(.load)
        return profiles[userID]
    }

    @discardableResult
    public func saveProfile(_ profile: UserProfile) async throws -> UserProfile {
        try await apply(.save)
        // Mirror `FirestoreUserProfileService` — see the comment over
        // its `saveProfile(_:)` for the full reasoning. tl;dr: the
        // draft layer always stamps `createdAt: now`, so the service
        // is the single point that preserves the immutable
        // registration timestamp across re-saves.
        let stored: UserProfile
        if let existing = profiles[profile.userID], existing.createdAt != profile.createdAt {
            stored = UserProfile(
                userID: profile.userID,
                firstName: profile.firstName,
                lastName: profile.lastName,
                countryCode: profile.countryCode,
                baseCurrencyCode: profile.baseCurrencyCode,
                avatarURL: profile.avatarURL,
                privacyAcceptedAt: profile.privacyAcceptedAt,
                createdAt: existing.createdAt,
                updatedAt: profile.updatedAt
            )
        } else {
            stored = profile
        }
        profiles[profile.userID] = stored
        broadcast(stored, for: profile.userID)
        return stored
    }

    public nonisolated func profileStream(for userID: String) -> AsyncStream<UserProfile?> {
        AsyncStream<UserProfile?> { continuation in
            let id = UUID()
            Task { await self.attach(id: id, userID: userID, continuation: continuation) }
            continuation.onTermination = { _ in
                Task { await self.detach(id: id, userID: userID) }
            }
        }
    }

    // MARK: - Private

    private func apply(_ method: Method) async throws {
        let scenario = overrides[method] ?? defaultScenario
        switch scenario {
        case .success:
            return
        case .delayedSuccess(let delay):
            try await Task.sleep(for: delay)
        case .failure(let error):
            throw error
        }
    }

    private func broadcast(_ profile: UserProfile?, for userID: String) {
        for continuation in streams[userID, default: [:]].values {
            continuation.yield(profile)
        }
    }

    private func attach(id: UUID, userID: String, continuation: AsyncStream<UserProfile?>.Continuation) {
        streams[userID, default: [:]][id] = continuation
        continuation.yield(profiles[userID])
    }

    private func detach(id: UUID, userID: String) {
        streams[userID]?[id] = nil
    }
}
