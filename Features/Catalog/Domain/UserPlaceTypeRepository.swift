import Foundation

/// Persistence boundary for user-created place types.
///
/// Mirror of `UserDrinkTypeRepository` / `UserDrinkSizeRepository`
/// so the three custom-entity surfaces stay symmetric — same
/// observation contract, same per-call `userID`, same error
/// surface. Kept as a separate protocol (instead of a generic
/// catalog repository) because the AddRecord ViewModel composes
/// them explicitly and a single fat protocol would force every
/// call site to re-state which collection it cared about.
public protocol UserPlaceTypeRepository: Sendable {

    /// Snapshot stream of the user's custom place types. Emits
    /// the current state immediately, then on every change.
    /// Cancelling the stream's underlying task removes the
    /// listener.
    func observe(userID: String) -> AsyncStream<[UserPlaceType]>

    /// Persists a new place type. The repository does not
    /// generate the id — `UserPlaceType` already owns one, so
    /// callers (or tests) can pre-create the value object and
    /// assert on its fields end-to-end.
    func add(_ type: UserPlaceType, userID: String) async throws

    /// Persists an edit (rename / change emoji) of an existing
    /// place type (Phase 7 / C77 — Settings → My Catalogs).
    ///
    /// Mirrors `UserDrinkTypeRepository.update` byte-for-byte —
    /// caller preserves `id` and `createdAt`, repository writes the
    /// full document. Records referencing this id re-render with
    /// the new label automatically.
    func update(_ type: UserPlaceType, userID: String) async throws

    /// Removes the place type with the given id. Records that
    /// still reference the deleted id keep their `placeTypeID`
    /// value — UI renders a neutral fallback. We don't try to
    /// re-stamp historical records: that would require a backend
    /// query and quietly mutate audit data.
    func delete(id: UUID, userID: String) async throws
}

// MARK: - Errors

/// Domain error surface for `UserPlaceTypeRepository`.
///
/// Mirrors the shape of the drink-type / drink-size errors so the
/// AddRecord error translation can reuse the same alert pattern.
public enum UserPlaceTypeRepositoryError: Error, Equatable, Sendable {
    case permissionDenied
    case offline
    case invalid
    case underlying(String)
}
