import Foundation
import FirebaseFirestore

/// Production `UserProfileService` backed by Cloud Firestore.
///
/// One profile lives at `/users/{uid}` per user, and the same path
/// owns the `records` subcollection (`FirestoreRecordRepository`).
/// Holding both under the same parent gives security rules a single
/// `isOwner(uid)` predicate to reason about.
///
/// Why we replaced the UserDefaults service
/// ----------------------------------------
///
/// Phase 1's UserDefaults-backed implementation was a per-device
/// store: a user who installed Coffee on a second device would have
/// to fill the wizard again. Firestore gives us cross-device sync
/// transparently, and the SDK's persistent cache (configured to
/// 100 MiB in `CoffeeApp.init`) handles the offline-first case the
/// UserDefaults version was solving.
///
/// Sync semantics
/// --------------
///
/// `profileStream` uses `addSnapshotListener` so any update on
/// device A propagates to device B's listener within a few hundred
/// ms. The first emitted value comes from the offline cache when
/// available, then a network-fresh value, then any subsequent
/// changes. ViewModels treat each emission as a full replacement.
///
/// Migration path
/// --------------
///
/// All previously-saved profiles are throwaway test data (confirmed
/// before C21). New users go straight through the wizard against
/// Firestore. No back-compat code paths.
public final class FirestoreUserProfileService: UserProfileService, @unchecked Sendable {

    // MARK: - Constants

    private static let collectionName = "users"

    // MARK: - Dependencies

    private let firestore: Firestore
    private let mapper: UserProfileFirestoreMapper

    // MARK: - Init

    /// - Parameter firestore: Defaults to the shared `Firestore`
    ///   instance. Tests against the emulator inject a configured
    ///   instance pointing at `localhost:8080`.
    /// - Parameter mapper: Defaults to a fresh mapper. Stateless —
    ///   exposed for tests.
    public init(
        firestore: Firestore = .firestore(),
        mapper: UserProfileFirestoreMapper = UserProfileFirestoreMapper()
    ) {
        self.firestore = firestore
        self.mapper = mapper
    }

    // MARK: - UserProfileService

    public func loadProfile(for userID: String) async throws -> UserProfile? {
        guard !userID.isEmpty else {
            // Caller bug: protocol promises a real userID. We surface
            // it as `notFound` rather than a precondition failure
            // because routing code already handles `nil` cleanly and
            // a crash here would mask whatever upstream issue handed
            // us the empty string.
            return nil
        }

        let docRef = firestore.collection(Self.collectionName).document(userID)
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await docRef.getDocument()
        } catch {
            throw Self.translate(error)
        }

        guard snapshot.exists, let data = snapshot.data() else {
            // Not an error — this is the "first launch, no profile yet"
            // path the wizard depends on.
            return nil
        }

        do {
            return try mapper.decode(data, documentID: snapshot.documentID)
        } catch {
            throw UserProfileError.unknown(Self.describe(decodingError: error))
        }
    }

    @discardableResult
    public func saveProfile(_ profile: UserProfile) async throws -> UserProfile {
        guard !profile.userID.isEmpty else {
            throw UserProfileError.unknown("profile.userID is empty")
        }
        let docRef = firestore.collection(Self.collectionName).document(profile.userID)
        let payload = mapper.encode(profile)
        do {
            // Whole-document set: profile is a self-contained value
            // object, partial writes only obscure conflicts (matches
            // the pattern in `FirestoreRecordRepository`).
            try await docRef.setData(payload)
        } catch {
            throw Self.translate(error)
        }
        return profile
    }

    public func profileStream(for userID: String) -> AsyncStream<UserProfile?> {
        AsyncStream { continuation in
            guard !userID.isEmpty else {
                continuation.yield(nil)
                continuation.finish()
                return
            }

            let docRef = firestore.collection(Self.collectionName).document(userID)
            let listener = docRef.addSnapshotListener { [mapper] snapshot, error in
                if let error {
                    // Listener errors usually mean permission revoked
                    // (the user signed out under us) or transient
                    // network issues. We yield `nil` and let the
                    // router re-route — re-throwing through an
                    // AsyncStream isn't ergonomic.
                    _ = error
                    continuation.yield(nil)
                    return
                }
                guard let snapshot, snapshot.exists, let data = snapshot.data() else {
                    continuation.yield(nil)
                    return
                }
                let profile = try? mapper.decode(data, documentID: snapshot.documentID)
                continuation.yield(profile)
            }

            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }

    // MARK: - Error mapping

    private static func translate(_ error: Error) -> UserProfileError {
        let ns = error as NSError
        guard ns.domain == FirestoreErrorDomain else {
            return .unknown(ns.localizedDescription)
        }
        switch ns.code {
        case FirestoreErrorCode.notFound.rawValue:
            return .notFound
        case FirestoreErrorCode.permissionDenied.rawValue:
            return .permissionDenied
        case FirestoreErrorCode.unavailable.rawValue:
            return .networkUnavailable
        default:
            return .unknown(ns.localizedDescription)
        }
    }

    private static func describe(decodingError error: Error) -> String {
        if let mapperError = error as? UserProfileFirestoreMapper.DecodingError {
            switch mapperError {
            case .missingOrInvalidField(let path):
                return "missingOrInvalidField(\(path))"
            case .userIDMismatch(let documentID, let embeddedUserID):
                return "userIDMismatch(documentID=\(documentID), embedded=\(embeddedUserID ?? "nil"))"
            case .invalidAvatarURL(let value):
                return "invalidAvatarURL(\(value))"
            }
        }
        return String(describing: error)
    }
}
