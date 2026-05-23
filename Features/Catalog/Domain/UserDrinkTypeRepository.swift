import Foundation

/// Persistence boundary for user-created drink types.
///
/// One repository per data shape (sizes and place types arrive in
/// C33/C34 with their own protocols) keeps each surface narrow and
/// avoids mid-protocol stubs while Phase 3 lands incrementally.
///
/// - `observe(userID:)` is the live source of truth. Production is
///   backed by a Firestore snapshot listener that emits the current
///   collection, then again on every change.
/// - `add(_:userID:)` and `delete(id:userID:)` stamp ownership and
///   write to the user's subcollection. Both are idempotent on the
///   network layer but the ViewModel still gates writes by
///   validating input through `UserDrinkType.validate(...)`.
///
/// The `userID` argument is *required* on every call rather than
/// captured on init — a single repository instance lives for the
/// lifetime of the app, but the authenticated user can change at
/// any moment (sign-out, account-switch). Threading the uid through
/// each call keeps that fact explicit and stops stale subscriptions
/// from silently outliving a sign-out.
public protocol UserDrinkTypeRepository: Sendable {

    /// Snapshot stream of the user's custom drink types. Emits the
    /// current state immediately, then on every change. Cancelling
    /// the stream's underlying task removes the listener.
    func observe(userID: String) -> AsyncStream<[UserDrinkType]>

    /// Persists a new drink type. The repository does not generate
    /// the id — `UserDrinkType` already owns one, so callers (or
    /// tests) can pre-create the value object and assert on its
    /// fields end-to-end.
    func add(_ type: UserDrinkType, userID: String) async throws

    /// Persists an edit (rename / change emoji) of an existing
    /// drink type (Phase 7 / C77 — Settings → My Catalogs).
    ///
    /// The id and `createdAt` MUST be preserved by the caller
    /// (`MyCatalogsViewModel.updateDrinkType` rebuilds the value
    /// object with the same `id` + `createdAt` but new `name` and
    /// `emoji`). The repository writes the full document, not a
    /// merge — keeps Firestore + InMemory parity simple, no
    /// `FieldValue` bookkeeping. Records referencing this id
    /// re-render with the new label automatically (id is the
    /// stable foreign key, name/emoji are display).
    func update(_ type: UserDrinkType, userID: String) async throws

    /// Removes the drink type with the given id. Records that still
    /// reference the deleted id keep their `drinkTypeID` value —
    /// UI renders an "Unknown drink" fallback. We don't try to
    /// re-stamp historical records: that would require a backend
    /// query and quietly mutate audit data.
    func delete(id: UUID, userID: String) async throws
}

// MARK: - Errors

/// Domain error surface for `UserDrinkTypeRepository`.
///
/// Mirrors `RecordRepositoryError` so the `AddRecordError` /
/// banner pattern can be reused by the ViewModel without inventing
/// a new error type. `.invalid` covers Firestore field-shape
/// rejections that get past client-side validation (rare —
/// security-rules level guard).
public enum UserDrinkTypeRepositoryError: Error, Equatable, Sendable {
    case permissionDenied
    case offline
    case invalid
    case underlying(String)
}
