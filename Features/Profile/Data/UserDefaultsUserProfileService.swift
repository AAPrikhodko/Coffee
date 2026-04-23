import Foundation

/// Lightweight `UserProfileService` that persists profiles as JSON blobs
/// in `UserDefaults`, keyed by `userID`.
///
/// Used as the production implementation throughout **Phase 1** so that
/// a signed-in user who finishes the profile wizard still sees their
/// profile after relaunching the app. **Phase 2** swaps this for a
/// Firestore-backed implementation; the protocol surface is unchanged.
///
/// Trade-offs:
/// - Avatar bytes are *not* stored here — `UserProfile.avatarURL` is
///   always `nil` until Phase 2 wires Firebase Storage.
/// - No multi-device sync. Two devices produce two independent copies of
///   the profile; the Firestore implementation resolves that.
/// - No historical versioning. The `*.v1` keys leave room for a future
///   schema migration without touching older builds.
public final class UserDefaultsUserProfileService: UserProfileService, @unchecked Sendable {

    // MARK: - Storage

    private static let keyPrefix = "userProfile.v1."

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// Serialises mutations / stream delivery. UserDefaults itself is
    /// thread-safe, but our continuation bookkeeping is not.
    private let lock = NSLock()

    /// Active continuations keyed by userID → streamID.
    private var streams: [String: [UUID: AsyncStream<UserProfile?>.Continuation]] = [:]

    // MARK: - Init

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    // MARK: - UserProfileService

    public func loadProfile(for userID: String) async throws -> UserProfile? {
        readProfile(for: userID)
    }

    @discardableResult
    public func saveProfile(_ profile: UserProfile) async throws -> UserProfile {
        let stored = profile
        try writeProfile(stored)
        broadcast(stored, for: profile.userID)
        return stored
    }

    public func profileStream(for userID: String) -> AsyncStream<UserProfile?> {
        AsyncStream<UserProfile?> { continuation in
            let id = UUID()
            self.attach(id: id, userID: userID, continuation: continuation)
            continuation.onTermination = { [weak self] _ in
                self?.detach(id: id, userID: userID)
            }
        }
    }

    // MARK: - Debug

    /// Removes a profile from storage — used by debug resets and account
    /// deletion flows (Phase 1 does not have true account deletion yet,
    /// but this keeps the surface ready for it).
    public func deleteProfile(for userID: String) {
        defaults.removeObject(forKey: Self.storageKey(for: userID))
        broadcast(nil, for: userID)
    }

    // MARK: - Internals

    private static func storageKey(for userID: String) -> String {
        keyPrefix + userID
    }

    private func readProfile(for userID: String) -> UserProfile? {
        guard let data = defaults.data(forKey: Self.storageKey(for: userID)) else {
            return nil
        }
        return try? decoder.decode(UserProfile.self, from: data)
    }

    private func writeProfile(_ profile: UserProfile) throws {
        let data = try encoder.encode(profile)
        defaults.set(data, forKey: Self.storageKey(for: profile.userID))
    }

    private func attach(id: UUID, userID: String, continuation: AsyncStream<UserProfile?>.Continuation) {
        lock.lock()
        streams[userID, default: [:]][id] = continuation
        let current = readProfile(for: userID)
        lock.unlock()
        continuation.yield(current)
    }

    private func detach(id: UUID, userID: String) {
        lock.lock()
        defer { lock.unlock() }
        streams[userID]?[id] = nil
    }

    private func broadcast(_ profile: UserProfile?, for userID: String) {
        lock.lock()
        let continuations = streams[userID, default: [:]].values
        lock.unlock()
        for continuation in continuations {
            continuation.yield(profile)
        }
    }
}
