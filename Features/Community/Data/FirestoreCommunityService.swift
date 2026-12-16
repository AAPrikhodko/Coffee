import Foundation
import FirebaseFirestore

/// `CommunityService` over Firestore (C137). The public profile is a
/// single document; posts follow it server-side (`syncFeedPost`).
public final class FirestoreCommunityService: CommunityService, @unchecked Sendable {

    private typealias C = CommunityFirestoreMapper.Collection
    private typealias P = CommunityFirestoreMapper.ProfileKey

    private let firestore: Firestore
    private let mapper: CommunityFirestoreMapper

    public init(
        firestore: Firestore = .firestore(),
        mapper: CommunityFirestoreMapper = CommunityFirestoreMapper()
    ) {
        self.firestore = firestore
        self.mapper = mapper
    }

    // MARK: - Profile

    public func profileStream(for userID: String) -> AsyncStream<CommunityProfile?> {
        AsyncStream { continuation in
            guard !userID.isEmpty else {
                continuation.yield(nil)
                continuation.finish()
                return
            }
            let listener = profileRef(userID).addSnapshotListener { [mapper] snapshot, _ in
                guard let snapshot, snapshot.exists,
                      let data = snapshot.data(with: .estimate)
                else {
                    continuation.yield(nil)
                    return
                }
                continuation.yield(try? mapper.decodeProfile(data, documentID: snapshot.documentID))
            }
            continuation.onTermination = { _ in listener.remove() }
        }
    }

    public func loadProfile(for userID: String) async throws -> CommunityProfile? {
        guard !userID.isEmpty else { return nil }
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await profileRef(userID).getDocument()
        } catch {
            throw Self.translate(error)
        }
        guard snapshot.exists, let data = snapshot.data(with: .estimate) else { return nil }
        do {
            return try mapper.decodeProfile(data, documentID: snapshot.documentID)
        } catch {
            throw CommunityError.unknown(String(describing: error))
        }
    }

    @discardableResult
    public func join(_ request: CommunityJoinRequest) async throws -> CommunityProfile {
        do {
            try await profileRef(request.userID).setData(mapper.encodeJoin(request))
        } catch {
            throw Self.translate(error)
        }
        guard let profile = try await loadProfile(for: request.userID) else {
            throw CommunityError.unknown("profile missing after join")
        }
        return profile
    }

    public func updateDetails(
        for userID: String,
        displayName: String,
        avatarURL: URL?,
        countryCode: String,
        achievementIDs: [String]
    ) async throws {
        do {
            try await profileRef(userID).updateData([
                P.displayName: displayName,
                P.avatarURL: avatarURL.map { $0.absoluteString as Any } ?? FieldValue.delete(),
                P.countryCode: countryCode,
                P.achievementIDs: achievementIDs,
                P.updatedAt: FieldValue.serverTimestamp(),
            ])
        } catch {
            throw Self.translate(error)
        }
    }

    public func leave(_ profile: CommunityProfile) async throws {
        do {
            try await profileRef(profile.userID).delete()
        } catch {
            throw Self.translate(error)
        }
    }

    public func setSharingPaused(_ paused: Bool, for userID: String) async throws {
        do {
            try await profileRef(userID).updateData([
                P.sharingPaused: paused,
                P.updatedAt: FieldValue.serverTimestamp(),
            ])
        } catch {
            throw Self.translate(error)
        }
    }

    public func clearPosts(for userID: String) async throws {
        do {
            try await profileRef(userID).updateData([
                P.postsClearedAt: FieldValue.serverTimestamp(),
                P.updatedAt: FieldValue.serverTimestamp(),
            ])
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Blocks

    public func blockedUserIDsStream(for userID: String) -> AsyncStream<Set<String>> {
        AsyncStream { continuation in
            guard !userID.isEmpty else {
                continuation.yield([])
                continuation.finish()
                return
            }
            let listener = blocksRef(userID).addSnapshotListener { snapshot, _ in
                continuation.yield(Set(snapshot?.documents.map(\.documentID) ?? []))
            }
            continuation.onTermination = { _ in listener.remove() }
        }
    }

    public func block(_ blockedID: String, by userID: String) async throws {
        do {
            try await blocksRef(userID).document(blockedID).setData([
                "createdAt": FieldValue.serverTimestamp(),
            ])
        } catch {
            throw Self.translate(error)
        }
    }

    public func unblock(_ blockedID: String, by userID: String) async throws {
        do {
            try await blocksRef(userID).document(blockedID).delete()
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Reports

    public func report(
        _ target: CommunityReportTarget,
        reason: CommunityReportReason,
        by reporterID: String
    ) async throws {
        let ref = firestore.collection(C.reports)
            .document(target.reportDocumentID(reporterID: reporterID))
        do {
            try await ref.setData(mapper.encodeReport(target, reason: reason, reporterID: reporterID))
        } catch {
            // Reports cannot be read back, so an existing one surfaces
            // as a refused update: the same person reporting again.
            let translated = Self.translate(error)
            throw translated == .permissionDenied ? CommunityError.alreadyReported : translated
        }
    }

    // MARK: - Private

    private func profileRef(_ userID: String) -> DocumentReference {
        firestore.collection(C.publicProfiles).document(userID)
    }

    private func blocksRef(_ userID: String) -> CollectionReference {
        firestore.collection(C.users).document(userID).collection(C.blocks)
    }

    static func translate(_ error: Error) -> CommunityError {
        let ns = error as NSError
        guard ns.domain == FirestoreErrorDomain else {
            return .unknown(ns.localizedDescription)
        }
        switch ns.code {
        case FirestoreErrorCode.permissionDenied.rawValue: return .permissionDenied
        case FirestoreErrorCode.unavailable.rawValue: return .networkUnavailable
        default: return .unknown(ns.localizedDescription)
        }
    }
}
