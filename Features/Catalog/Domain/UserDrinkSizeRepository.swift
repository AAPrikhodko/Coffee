import Foundation

/// Persistence boundary for user-created drink sizes.
///
/// Mirror of `UserDrinkTypeRepository` so the two surfaces stay
/// symmetric — same observation contract, same per-call `userID`,
/// same error surface. Kept as a separate protocol (instead of a
/// generic catalog repository) because the AddRecord ViewModel
/// composes them explicitly and a single fat protocol would force
/// every call site to re-state which collection it cared about.
///
/// - `observe(userID:)` is the live source of truth. Production is
///   backed by a Firestore snapshot listener that emits the current
///   collection, then again on every change.
/// - `add(_:userID:)` and `delete(id:userID:)` stamp ownership and
///   write to the user's subcollection. Both are idempotent on the
///   network layer but the ViewModel still gates writes by
///   validating input through `UserDrinkSize.validate(...)`.
public protocol UserDrinkSizeRepository: Sendable {

    /// Snapshot stream of the user's custom drink sizes. Emits the
    /// current state immediately, then on every change. Cancelling
    /// the stream's underlying task removes the listener.
    func observe(userID: String) -> AsyncStream<[UserDrinkSize]>

    /// Persists a new drink size. The repository does not generate
    /// the id — `UserDrinkSize` already owns one, so callers (or
    /// tests) can pre-create the value object and assert on its
    /// fields end-to-end.
    func add(_ size: UserDrinkSize, userID: String) async throws

    /// Removes the drink size with the given id. Records that still
    /// reference the deleted id keep their `drinkSizeID` value —
    /// UI renders no size badge as a fallback. We don't try to
    /// re-stamp historical records: that would require a backend
    /// query and quietly mutate audit data.
    func delete(id: UUID, userID: String) async throws
}

// MARK: - Errors

/// Domain error surface for `UserDrinkSizeRepository`.
///
/// Mirrors `UserDrinkTypeRepositoryError` so the AddRecord error
/// translation reuses the same alert/banner pattern.
public enum UserDrinkSizeRepositoryError: Error, Equatable, Sendable {
    case permissionDenied
    case offline
    case invalid
    case underlying(String)
}
