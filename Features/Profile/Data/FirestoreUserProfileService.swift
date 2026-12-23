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

        let profile: UserProfile
        do {
            profile = try mapper.decode(data, documentID: snapshot.documentID)
        } catch {
            throw UserProfileError.unknown(Self.describe(decodingError: error))
        }

        // The router loads the profile once per launch, so this is where a
        // new version of the app gets noted.
        noteVersion(in: docRef, storing: data)
        return profile
    }

    @discardableResult
    public func saveProfile(_ profile: UserProfile) async throws -> UserProfile {
        guard !profile.userID.isEmpty else {
            throw UserProfileError.unknown("profile.userID is empty")
        }
        let docRef = firestore.collection(Self.collectionName).document(profile.userID)

        // Preserve original `createdAt` across re-saves
        // -----------------------------------------------------------
        // `UserProfileDraft.build(...)` always stamps `createdAt: now`
        // because the draft has no idea whether the user is creating
        // their first profile or editing an existing one. If we trust
        // the incoming value blindly we silently reset the user's
        // registration date every time the profile is re-saved (e.g.
        // re-onboarding after sign-out, future Settings edits in
        // Phase 7). That breaks two invariants downstream:
        //   • Charts / Calendar floor every period query to
        //     `profile.createdAt`; bumping it forward retroactively
        //     hides records dated before the new value.
        //   • The cohort / "joined on" semantics of the field are
        //     supposed to be immutable.
        //
        // The fix: read the existing doc, take its `createdAt` if
        // present, otherwise fall back to the incoming value (first
        // save). The read-then-set is not transactional, but for a
        // single user editing their own profile the worst-case race
        // is two devices both reading the same `createdAt` and both
        // writing it back — fine.
        let preservedCreatedAt: Date
        do {
            let snapshot = try await docRef.getDocument()
            if snapshot.exists,
               let raw = snapshot.data()?[UserProfileFirestoreMapper.FieldKey.createdAt] as? Timestamp {
                preservedCreatedAt = raw.dateValue()
            } else {
                preservedCreatedAt = profile.createdAt
            }
        } catch {
            throw Self.translate(error)
        }

        let preserved: UserProfile
        if preservedCreatedAt == profile.createdAt {
            preserved = profile
        } else {
            preserved = UserProfile(
                userID: profile.userID,
                firstName: profile.firstName,
                lastName: profile.lastName,
                countryCode: profile.countryCode,
                baseCurrencyCode: profile.baseCurrencyCode,
                avatarURL: profile.avatarURL,
                privacyAcceptedAt: profile.privacyAcceptedAt,
                createdAt: preservedCreatedAt,
                updatedAt: profile.updatedAt
            )
        }

        let payload = mapper.encode(preserved)
        do {
            // Whole-document set: profile is a self-contained value
            // object, partial writes only obscure conflicts (matches
            // the pattern in `FirestoreRecordRepository`).
            try await docRef.setData(payload)
        } catch {
            throw Self.translate(error)
        }
        return preserved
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

    // MARK: - App version

    /// Only for a profile that is already there, and with `updateData`,
    /// which never creates a document: a version on its own would be an
    /// unreadable profile. Not awaited and not reported, so it cannot
    /// hold up the launch.
    private func noteVersion(in document: DocumentReference, storing data: [String: Any]) {
        guard let update = mapper.versionUpdate(for: data) else { return }
        document.updateData(update, completion: nil)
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
