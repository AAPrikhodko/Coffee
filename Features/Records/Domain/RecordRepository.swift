import Foundation

/// Errors a `RecordRepository` can surface to the presentation layer.
///
/// Each case maps to a user-visible failure mode (the UI translates
/// them into copy via `Localizable.xcstrings`). New backends should
/// reuse these cases rather than introducing parallel hierarchies —
/// `notFound` from Firestore and `notFound` from the in-memory mock
/// must be indistinguishable to ViewModels.
public enum RecordRepositoryError: Error, Equatable, Sendable {
    /// The requested record id doesn't exist (or was already deleted).
    case notFound
    /// Caller is not allowed to read/write the targeted record. In
    /// practice this only fires when a user attempts to access a
    /// record that doesn't belong to them — Firestore security rules
    /// reject the read before the SDK ever sees the document.
    case permissionDenied
    /// Network is unreachable AND offline cache has nothing for the
    /// query. `RecordRepository` implementations are expected to
    /// transparently serve cached data whenever it exists; this case
    /// only fires on first launch with no cache.
    case offline
    /// Surface for any other underlying failure (Firestore decode
    /// errors, transient backend issues). The wrapped error is
    /// preserved for logging via `AppError`.
    case underlying(Error)

    public static func == (lhs: RecordRepositoryError, rhs: RecordRepositoryError) -> Bool {
        switch (lhs, rhs) {
        case (.notFound, .notFound), (.permissionDenied, .permissionDenied), (.offline, .offline):
            return true
        case (.underlying(let l), .underlying(let r)):
            return (l as NSError) == (r as NSError)
        default:
            return false
        }
    }
}

/// One paginated slice of records, plus a continuation cursor.
///
/// The repository never exposes Firestore's `DocumentSnapshot` cursor
/// type to the rest of the app — it would couple ViewModels to the
/// SDK and break the in-memory mock used in tests. Instead each page
/// hands back an opaque `cursor` string the caller passes back to
/// fetch the next page, or `nil` to indicate "this is the last page".
public struct RecordPage: Equatable, Sendable {
    public let records: [Record]
    public let cursor: String?

    public init(records: [Record], cursor: String?) {
        self.records = records
        self.cursor = cursor
    }
}

/// Read/write surface for the user's records collection.
///
/// All methods are user-scoped: implementations resolve the current
/// user from their own auth dependency rather than taking a `userID`
/// per call. This keeps callers from accidentally fetching another
/// user's data and matches the Firestore path layout
/// (`/users/{uid}/records/{id}`).
public protocol RecordRepository: AnyObject, Sendable {

    /// Inserts `record` and returns the canonical version persisted by
    /// the backend (with server-set `createdAt`/`updatedAt` if they
    /// differ from what the client sent).
    func create(_ record: Record) async throws -> Record

    /// Replaces the record with the same `id`. Throws `.notFound`
    /// when the id has been deleted on another device since the
    /// caller last fetched it.
    func update(_ record: Record) async throws -> Record

    /// Permanently removes the record. Idempotent — deleting an
    /// already-deleted id is a no-op rather than a `.notFound` error,
    /// because the user-visible result is the same either way.
    func delete(id: UUID) async throws

    /// Fetches a single record by id. Returns `.notFound` rather
    /// than `nil` so the caller can't accidentally treat a missing
    /// record as a successful empty case.
    func fetch(id: UUID) async throws -> Record

    /// Loads a page of records, newest-first by `date`.
    ///
    /// - Parameters:
    ///   - limit: Maximum number of records in the returned page.
    ///   - cursor: Opaque continuation token returned by the previous
    ///     `fetchPage` call, or `nil` to start at the top.
    func fetchPage(limit: Int, cursor: String?) async throws -> RecordPage

    /// Live stream of changes to the user's records. Backed by
    /// Firestore's snapshot listener in production; replays the
    /// in-memory state on every mutation in the mock.
    ///
    /// The first emitted value is always the current full state of
    /// the collection (loaded from cache or network). Subsequent
    /// values reflect inserts / updates / deletes as they happen.
    func observeAll() -> AsyncStream<[Record]>
}
