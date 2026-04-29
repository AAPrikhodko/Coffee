import Foundation
import FirebaseFirestore
import FirebaseAuth

/// Production `RecentPlacesRepository` backed by Cloud Firestore.
///
/// Path: `/users/{uid}/recentPlaces/{recentPlaceID}`. The document
/// id is the wrapped `Place.id` (a UUID string) — same place
/// upserted twice updates the existing doc rather than spawning a
/// duplicate.
///
/// Cap policy
/// ----------
/// `Location.recentPlacesCap` (5). Enforced client-side after
/// every successful upsert: we read the current snapshot, count
/// entries, and delete the oldest ones in a single batched write.
/// This is best-effort; in the rare race where two upserts run
/// in parallel, we may briefly have 6 docs. Firestore catches up
/// by the next snapshot read.
public final class FirestoreRecentPlacesRepository: Location.RecentPlacesRepository, @unchecked Sendable {

    private let firestore: Firestore
    private let mapper: RecentPlaceFirestoreMapper
    private let currentUserID: @Sendable () -> String?

    public init(
        firestore: Firestore = .firestore(),
        mapper: RecentPlaceFirestoreMapper = RecentPlaceFirestoreMapper(),
        currentUserID: @escaping @Sendable () -> String? = { Auth.auth().currentUser?.uid }
    ) {
        self.firestore = firestore
        self.mapper = mapper
        self.currentUserID = currentUserID
    }

    // MARK: - Observe

    public func observe(userID: String) -> AsyncStream<[Location.RecentPlace]> {
        AsyncStream { continuation in
            let collection = self.firestore
                .collection("users")
                .document(userID)
                .collection("recentPlaces")
            let listener = collection
                .order(by: RecentPlaceFirestoreMapper.FieldKey.lastUsedAt, descending: true)
                .limit(to: Location.recentPlacesCap)
                .addSnapshotListener { [mapper] snapshot, _ in
                    guard let documents = snapshot?.documents else {
                        continuation.yield([])
                        return
                    }
                    let decoded = documents.compactMap { doc -> Location.RecentPlace? in
                        try? mapper.decode(doc.data(), id: doc.documentID)
                    }
                    continuation.yield(decoded)
                }
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }

    // MARK: - Upsert

    public func upsert(_ place: Location.Place, userID: String, now: Date) async throws {
        try Self.assertCallerOwns(userID, currentUserID: currentUserID)
        let collection = firestore
            .collection("users")
            .document(userID)
            .collection("recentPlaces")
        let docRef = collection.document(place.id.uuidString)
        let recent = Location.RecentPlace(place: place, lastUsedAt: now)
        do {
            try await docRef.setData(mapper.encode(recent))
        } catch {
            throw Self.translate(error)
        }
        // Trim to cap. Read newest-first, skip the first `cap`,
        // delete the rest in a batch. Best-effort — if this throws
        // the user still keeps their newly-upserted entry, we just
        // leave a stale doc behind for the next upsert to clean.
        try? await trim(in: collection)
    }

    private func trim(in collection: CollectionReference) async throws {
        let snapshot = try await collection
            .order(by: RecentPlaceFirestoreMapper.FieldKey.lastUsedAt, descending: true)
            .getDocuments()
        let documents = snapshot.documents
        guard documents.count > Location.recentPlacesCap else { return }
        let stale = documents.dropFirst(Location.recentPlacesCap)
        let batch = firestore.batch()
        for doc in stale {
            batch.deleteDocument(doc.reference)
        }
        try await batch.commit()
    }

    // MARK: - Delete

    public func delete(id: UUID, userID: String) async throws {
        try Self.assertCallerOwns(userID, currentUserID: currentUserID)
        let docRef = firestore
            .collection("users")
            .document(userID)
            .collection("recentPlaces")
            .document(id.uuidString)
        do {
            try await docRef.delete()
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Helpers

    private static func assertCallerOwns(
        _ userID: String,
        currentUserID: @Sendable () -> String?
    ) throws {
        guard let signedIn = currentUserID(), !signedIn.isEmpty else {
            throw Location.RecentPlacesRepositoryError.permissionDenied
        }
        guard signedIn == userID else {
            throw Location.RecentPlacesRepositoryError.permissionDenied
        }
    }

    private static func translate(_ error: Error) -> Location.RecentPlacesRepositoryError {
        let ns = error as NSError
        guard ns.domain == FirestoreErrorDomain else {
            return .underlying(String(describing: error))
        }
        switch ns.code {
        case FirestoreErrorCode.permissionDenied.rawValue:
            return .permissionDenied
        case FirestoreErrorCode.unavailable.rawValue:
            return .offline
        default:
            return .underlying(String(describing: error))
        }
    }
}
