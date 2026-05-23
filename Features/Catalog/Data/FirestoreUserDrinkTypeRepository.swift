import Foundation
import FirebaseFirestore
import FirebaseAuth

/// Production `UserDrinkTypeRepository` backed by Cloud Firestore.
///
/// Path: `/users/{uid}/drinkTypes/{drinkTypeID}` (D1 of the Phase 3
/// kickoff). Each user's drinks live under their own subcollection
/// so security rules and snapshot listeners stay symmetric with the
/// records subcollection.
///
/// Offline persistence is enabled at SDK level (see `CoffeeApp.init`),
/// so reads served from cache work without any extra plumbing here.
public final class FirestoreUserDrinkTypeRepository: UserDrinkTypeRepository, @unchecked Sendable {

    private let firestore: Firestore
    private let mapper: UserDrinkTypeFirestoreMapper
    private let currentUserID: @Sendable () -> String?

    /// - Parameters:
    ///   - firestore: Defaults to `Firestore.firestore()`. Tests
    ///     against the emulator pass an instance pointed at
    ///     `localhost:8080`.
    ///   - mapper: Stateless encoder/decoder. Exposed for tests
    ///     that want to override the field shape.
    ///   - currentUserID: Closure resolving the active uid. Used
    ///     defensively to verify the caller-supplied `userID`
    ///     matches the signed-in user before issuing a write —
    ///     prevents a stale ViewModel from writing into another
    ///     account's subcollection during sign-out flicker.
    public init(
        firestore: Firestore = .firestore(),
        mapper: UserDrinkTypeFirestoreMapper = UserDrinkTypeFirestoreMapper(),
        currentUserID: @escaping @Sendable () -> String? = { Auth.auth().currentUser?.uid }
    ) {
        self.firestore = firestore
        self.mapper = mapper
        self.currentUserID = currentUserID
    }

    // MARK: - UserDrinkTypeRepository

    public func observe(userID: String) -> AsyncStream<[UserDrinkType]> {
        AsyncStream { continuation in
            let collection = self.firestore
                .collection("users")
                .document(userID)
                .collection("drinkTypes")

            let listener = collection
                // Newest first matches the picker's intended UX
                // (recently-added at the top of "My drinks").
                .order(by: UserDrinkTypeFirestoreMapper.FieldKey.createdAt, descending: true)
                .addSnapshotListener { [mapper] snapshot, _ in
                    guard let documents = snapshot?.documents else {
                        continuation.yield([])
                        return
                    }
                    let decoded = documents.compactMap { doc -> UserDrinkType? in
                        try? mapper.decode(doc.data(), id: doc.documentID)
                    }
                    continuation.yield(decoded)
                }

            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }

    public func add(_ type: UserDrinkType, userID: String) async throws {
        try Self.assertCallerOwns(userID, currentUserID: currentUserID)
        let docRef = self.firestore
            .collection("users")
            .document(userID)
            .collection("drinkTypes")
            .document(type.id.uuidString)
        do {
            try await docRef.setData(mapper.encode(type))
        } catch {
            throw Self.translate(error)
        }
    }

    public func update(_ type: UserDrinkType, userID: String) async throws {
        try Self.assertCallerOwns(userID, currentUserID: currentUserID)
        let docRef = self.firestore
            .collection("users")
            .document(userID)
            .collection("drinkTypes")
            .document(type.id.uuidString)
        do {
            // Full-document write (not `merge: true`) — `add` and
            // `update` are byte-for-byte identical at the wire
            // level, but they're separate methods so call-sites
            // (and security rules) read clearly. Caller is
            // responsible for preserving `id` + `createdAt`.
            try await docRef.setData(mapper.encode(type))
        } catch {
            throw Self.translate(error)
        }
    }

    public func delete(id: UUID, userID: String) async throws {
        try Self.assertCallerOwns(userID, currentUserID: currentUserID)
        let docRef = self.firestore
            .collection("users")
            .document(userID)
            .collection("drinkTypes")
            .document(id.uuidString)
        do {
            try await docRef.delete()
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Private

    private static func assertCallerOwns(
        _ userID: String,
        currentUserID: @Sendable () -> String?
    ) throws {
        guard let signedIn = currentUserID(), !signedIn.isEmpty else {
            throw UserDrinkTypeRepositoryError.permissionDenied
        }
        guard signedIn == userID else {
            // The ViewModel passed a uid we're not signed in as.
            // Almost always a sign-out race; surface as
            // permissionDenied so the UI can prompt re-auth.
            throw UserDrinkTypeRepositoryError.permissionDenied
        }
    }

    private static func translate(_ error: Error) -> UserDrinkTypeRepositoryError {
        let ns = error as NSError
        guard ns.domain == FirestoreErrorDomain else {
            return .underlying(String(describing: error))
        }
        switch ns.code {
        case FirestoreErrorCode.permissionDenied.rawValue:
            return .permissionDenied
        case FirestoreErrorCode.unavailable.rawValue:
            return .offline
        case FirestoreErrorCode.invalidArgument.rawValue:
            return .invalid
        default:
            return .underlying(String(describing: error))
        }
    }
}
