import Foundation

/// Abstraction over the profile storage backend.
///
/// C13 only wires the mock; the Firestore-backed implementation lands in
/// Phase 2 together with the full data layer (records, places, favourites).
///
/// Every mutating method is `async throws` and throws a domain-shaped error.
/// Concrete implementations translate transport-specific errors to this
/// enum so consumers can exhaustively pattern-match.
public protocol UserProfileService: AnyObject, Sendable {
    /// Loads the profile for the given user. Returns `nil` if no profile
    /// has been saved yet — in that case the caller should route to the
    /// extended-registration wizard.
    func loadProfile(for userID: String) async throws -> UserProfile?

    /// Persists `profile`, overwriting any existing value for the same
    /// `userID`. Returns the saved profile so the caller can update its
    /// observable state with the server-assigned `updatedAt`.
    @discardableResult
    func saveProfile(_ profile: UserProfile) async throws -> UserProfile

    /// Emits the current profile and every subsequent change. Used by the
    /// router to react to "profile just completed" without polling.
    func profileStream(for userID: String) -> AsyncStream<UserProfile?>
}

/// Canonical profile errors surfaced to the UI.
public enum UserProfileError: Error, Equatable, Sendable {
    case notFound
    case networkUnavailable
    case permissionDenied
    case unknown(String)
}
