import Foundation
import FirebaseFirestore
import FirebaseAuth

/// Production `RecordRepository` backed by Cloud Firestore.
///
/// Path layout: `/users/{uid}/records/{recordID}`. Each user owns a
/// dedicated subcollection so:
///
/// - Security rules can be expressed as a simple `request.auth.uid ==
///   uid` check on the parent path — no cross-document lookups
///   required and no risk of leaking another user's records.
/// - Snapshot listeners scope to one user's data, keeping payloads
///   small and the offline cache bounded.
/// - Sharding for paid-tier limits is trivial later: each user's
///   subcollection is independent.
///
/// Offline support is enabled at the SDK level (see `CoffeeApp.init`),
/// so reads transparently fall back to cache. Writes are queued
/// locally and replayed when the network returns.
///
/// All public methods are `@MainActor`-free so view models can call
/// them from any actor; internally we hop to the SDK on its preferred
/// dispatch queue via the SDK's own callbacks.
public final class FirestoreRecordRepository: RecordRepository, @unchecked Sendable {

    // MARK: - Dependencies

    private let firestore: Firestore
    private let mapper: RecordFirestoreMapper
    private let currentUserID: @Sendable () -> String?

    // MARK: - Init

    /// - Parameter firestore: Defaults to the shared `Firestore`
    ///   instance. Tests against the emulator inject a configured
    ///   instance pointing at `localhost:8080`.
    /// - Parameter mapper: Defaults to a fresh mapper. Stateless —
    ///   exposed for tests.
    /// - Parameter currentUserID: Closure resolving the active uid.
    ///   Defaults to `Auth.auth().currentUser?.uid` so callers don't
    ///   have to thread auth state through every call. Tests can
    ///   inject a closure returning a fixed uid.
    public init(
        firestore: Firestore = .firestore(),
        mapper: RecordFirestoreMapper = RecordFirestoreMapper(),
        currentUserID: @escaping @Sendable () -> String? = { Auth.auth().currentUser?.uid }
    ) {
        self.firestore = firestore
        self.mapper = mapper
        self.currentUserID = currentUserID
    }

    // MARK: - RecordRepository

    public func create(_ record: Record) async throws -> Record {
        let collection = try recordsCollection()
        try Self.assertOwnership(record: record, expectedUserID: collection.userID)
        let payload = mapper.encode(record)
        do {
            try await collection.reference.document(record.id.uuidString).setData(payload)
        } catch {
            throw Self.translate(error)
        }
        return record
    }

    public func update(_ record: Record) async throws -> Record {
        let collection = try recordsCollection()
        try Self.assertOwnership(record: record, expectedUserID: collection.userID)
        let docRef = collection.reference.document(record.id.uuidString)
        let payload = mapper.encode(record)
        do {
            // `setData(_:merge: false)` overwrites the document. We
            // deliberately don't merge — a record is a self-contained
            // value object and partial writes only obscure conflicts.
            try await docRef.setData(payload)
        } catch {
            throw Self.translate(error)
        }
        return record
    }

    public func delete(id: UUID) async throws {
        let collection = try recordsCollection()
        do {
            try await collection.reference.document(id.uuidString).delete()
        } catch {
            // Idempotency: deleting a non-existent doc is a no-op in
            // Firestore (it doesn't throw `notFound` for delete), so
            // any thrown error here is a real failure worth surfacing.
            throw Self.translate(error)
        }
    }

    public func fetch(id: UUID) async throws -> Record {
        let collection = try recordsCollection()
        let docRef = collection.reference.document(id.uuidString)
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await docRef.getDocument()
        } catch {
            throw Self.translate(error)
        }
        guard snapshot.exists, let data = snapshot.data() else {
            throw RecordRepositoryError.notFound
        }
        do {
            return try mapper.decode(data, id: snapshot.documentID)
        } catch {
            throw RecordRepositoryError.underlying(error)
        }
    }

    public func fetchPage(limit: Int, cursor: String?) async throws -> RecordPage {
        precondition(limit > 0, "fetchPage(limit:) requires a positive limit")

        let collection = try recordsCollection()
        var query: Query = collection.reference
            .order(by: RecordFirestoreMapper.FieldKey.date, descending: true)
            // Stable secondary sort so two records with the same date
            // never swap order between calls — this is what makes the
            // cursor reusable across pages.
            .order(by: FieldPath.documentID(), descending: true)
            .limit(to: limit)

        if let cursor, let anchor = PaginationCursor.decode(cursor) {
            query = query.start(after: [
                Timestamp(date: anchor.date),
                anchor.recordID
            ])
        }

        let snapshot: QuerySnapshot
        do {
            snapshot = try await query.getDocuments()
        } catch {
            throw Self.translate(error)
        }

        let records = try snapshot.documents.map { doc -> Record in
            do {
                return try mapper.decode(doc.data(), id: doc.documentID)
            } catch {
                throw RecordRepositoryError.underlying(error)
            }
        }

        // Build the next cursor from the last record in the page.
        // When fewer documents come back than `limit`, we've reached
        // the end and report `nil` so callers stop paginating.
        let nextCursor: String?
        if records.count == limit, let last = records.last {
            nextCursor = PaginationCursor(date: last.date, recordID: last.id.uuidString).encode()
        } else {
            nextCursor = nil
        }

        return RecordPage(records: records, cursor: nextCursor)
    }

    public func observeAll() -> AsyncStream<[Record]> {
        AsyncStream { continuation in
            let collection: ScopedCollection
            do {
                collection = try recordsCollection()
            } catch {
                // No authenticated user: emit empty state, then close.
                // ViewModels see "no records" and a sign-out flow takes
                // over via `AppRouter`.
                continuation.yield([])
                continuation.finish()
                return
            }

            let listener = collection.reference
                .order(by: RecordFirestoreMapper.FieldKey.date, descending: true)
                .addSnapshotListener(includeMetadataChanges: true) { [mapper] snapshot, error in
                    #if DEBUG
                    if let error {
                        print("[C90] FRR.snapshot ERROR: \(error.localizedDescription)")
                    }
                    #endif
                    guard let snapshot else {
                        #if DEBUG
                        print("[C90] FRR.snapshot nil snapshot, yielding []")
                        #endif
                        continuation.yield([])
                        return
                    }
                    let documents = snapshot.documents
                    let decoded = documents.compactMap { doc -> Record? in
                        try? mapper.decode(doc.data(), id: doc.documentID)
                    }
                    #if DEBUG
                    let pending = snapshot.metadata.hasPendingWrites
                    let cache = snapshot.metadata.isFromCache
                    print("[C90] FRR.snapshot docs=\(documents.count) decoded=\(decoded.count) pending=\(pending) cache=\(cache)")
                    #endif
                    continuation.yield(decoded)
                }

            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }

    // MARK: - Private helpers

    /// Couples a collection reference with the uid it points at so we
    /// can validate that records being written belong to the
    /// currently-authenticated user *before* hitting the network.
    /// Catches caller bugs ("trying to save a record for user A while
    /// signed in as user B") locally rather than via security rules.
    private struct ScopedCollection {
        let reference: CollectionReference
        let userID: String
    }

    private func recordsCollection() throws -> ScopedCollection {
        guard let uid = currentUserID(), !uid.isEmpty else {
            throw RecordRepositoryError.permissionDenied
        }
        let reference = firestore.collection("users").document(uid).collection("records")
        return ScopedCollection(reference: reference, userID: uid)
    }

    private static func assertOwnership(record: Record, expectedUserID: String) throws {
        guard record.userID == expectedUserID else {
            throw RecordRepositoryError.permissionDenied
        }
    }

    /// Maps `NSError`s out of the Firestore SDK into our domain error
    /// type. We intentionally don't expose `FirestoreErrorCode` to
    /// the rest of the app — view models only ever see the four cases
    /// in `RecordRepositoryError`.
    private static func translate(_ error: Error) -> RecordRepositoryError {
        let ns = error as NSError
        guard ns.domain == FirestoreErrorDomain else {
            return .underlying(error)
        }
        switch ns.code {
        case FirestoreErrorCode.notFound.rawValue:
            return .notFound
        case FirestoreErrorCode.permissionDenied.rawValue:
            return .permissionDenied
        case FirestoreErrorCode.unavailable.rawValue:
            // Firestore reports `unavailable` for transient network
            // failures and offline-with-no-cache. The cache branch is
            // what we model as `.offline`; transient failures are
            // rare enough that the user-visible "you're offline"
            // banner is the right thing to show in either case.
            return .offline
        default:
            return .underlying(error)
        }
    }
}

// MARK: - Pagination cursor

/// Opaque cursor used by `fetchPage`. Encodes the anchoring values
/// (date + record id) Firestore needs to resume a paginated query.
///
/// Wire format: `"<unix-millis>:<uuid-string>"`. We don't bother with
/// JSON or base64 — both fields are URL-safe ASCII already, and
/// callers treat the whole string as opaque.
struct PaginationCursor: Equatable {
    let date: Date
    let recordID: String

    func encode() -> String {
        let millis = Int64((date.timeIntervalSince1970 * 1000).rounded())
        return "\(millis):\(recordID)"
    }

    static func decode(_ raw: String) -> PaginationCursor? {
        let parts = raw.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let millis = Int64(parts[0]) else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let recordID = String(parts[1])
        guard !recordID.isEmpty else { return nil }
        return PaginationCursor(date: date, recordID: recordID)
    }
}
