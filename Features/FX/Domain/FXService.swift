import Foundation

/// Errors a `FXService` can surface to view models.
///
/// Modelled to match `RecordRepositoryError` so feature code can
/// translate both with the same `AppError` adapter. New backends
/// reuse these cases rather than introduce parallel hierarchies.
public enum FXServiceError: Error, Equatable, Sendable {
    /// No snapshot exists in the backend for the requested key.
    /// For `latestSnapshot()` this is theoretically possible only
    /// before the very first Cloud Function run; in practice the
    /// `/fx` collection is always populated.
    case notFound

    /// Caller is not authenticated or lacks read permission on the
    /// `/fx` collection. Security rules grant read to any signed-in
    /// user, so the most common cause is "logged out before the
    /// service finished a request".
    case permissionDenied

    /// Network unreachable AND offline cache is empty. Implementations
    /// transparently serve cached snapshots whenever they exist;
    /// this case only fires on first launch with no network.
    case offline

    /// Document exists but doesn't decode into `FXSnapshot`. The
    /// associated string is the failing field path, useful for logs.
    /// Surfaced as `.underlying` to view models — they don't need to
    /// distinguish these from generic backend failures.
    case invalidData(String)

    /// Anything else (transient backend failures, SDK bugs).
    case underlying(Error)

    public static func == (lhs: FXServiceError, rhs: FXServiceError) -> Bool {
        switch (lhs, rhs) {
        case (.notFound, .notFound),
             (.permissionDenied, .permissionDenied),
             (.offline, .offline):
            return true
        case (.invalidData(let l), .invalidData(let r)):
            return l == r
        case (.underlying(let l), .underlying(let r)):
            return (l as NSError) == (r as NSError)
        default:
            return false
        }
    }
}

/// Reads exchange-rate snapshots written by the `fxRefresh` Cloud
/// Function. View models go through this protocol rather than
/// touching Firestore directly so:
///
/// - Tests can swap in a deterministic mock without spinning up the
///   emulator.
/// - The wire format stays an implementation detail of `Data/`,
///   leaving room to migrate to a different source (or a different
///   storage layout) without rippling changes through the UI.
public protocol FXService: AnyObject, Sendable {

    /// Fetches the most recently published snapshot.
    ///
    /// Implementations resolve "latest" by querying `/fx` ordered
    /// by `date` descending, limit 1. The Firestore offline cache
    /// makes repeated calls cheap; callers don't need to memoise
    /// the result themselves.
    func latestSnapshot() async throws -> FXSnapshot

    /// Fetches the snapshot for a specific calendar day.
    ///
    /// - Parameter isoDate: ISO 8601 date string `YYYY-MM-DD`.
    ///   Matches the document id in Firestore, so this is just a
    ///   keyed read — no query, no scanning.
    ///
    /// Throws `.notFound` when no snapshot exists for that day.
    /// Weekends and ECB holidays don't produce new snapshots, so
    /// callers that want "the rate that applied on day X" should
    /// either fall back to the previous banking day themselves or
    /// just use `latestSnapshot()`.
    func fetchSnapshot(forISODate isoDate: String) async throws -> FXSnapshot
}
