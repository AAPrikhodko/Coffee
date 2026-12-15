import Foundation
import FirebaseFirestore

/// `FeedService` over Firestore (C137). Every query filters on
/// `status == "visible"`: the rules refuse a feed query that could
/// return hidden posts. Indexes are in `firestore.indexes.json`.
public final class FirestoreFeedService: FeedService, @unchecked Sendable {

    private typealias C = CommunityFirestoreMapper.Collection
    private typealias K = CommunityFirestoreMapper.PostKey

    private let firestore: Firestore
    private let mapper: CommunityFirestoreMapper

    public init(
        firestore: Firestore = .firestore(),
        mapper: CommunityFirestoreMapper = CommunityFirestoreMapper()
    ) {
        self.firestore = firestore
        self.mapper = mapper
    }

    public func latestPostsStream(limit: Int) -> AsyncStream<[FeedPost]> {
        AsyncStream { continuation in
            let listener = visiblePosts(limit: limit).addSnapshotListener { [mapper] snapshot, _ in
                guard let snapshot else { return }
                continuation.yield(Self.decode(snapshot.documents, mapper: mapper))
            }
            continuation.onTermination = { _ in listener.remove() }
        }
    }

    public func page(after cursor: FeedCursor?, limit: Int) async throws -> FeedPage {
        var query = visiblePosts(limit: limit)
        if let cursor {
            query = query.start(after: [Timestamp(date: cursor.createdAt), cursor.postID])
        }
        do {
            let snapshot = try await query.getDocuments()
            let posts = Self.decode(snapshot.documents, mapper: mapper)
            let next = snapshot.documents.count == limit ? posts.last.map(FeedCursor.init(after:)) : nil
            return FeedPage(posts: posts, nextCursor: next)
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    public func hasCheered(_ postID: String, userID: String) async throws -> Bool {
        do {
            return try await cheerRef(postID, userID).getDocument().exists
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    public func cheer(_ postID: String, userID: String) async throws {
        do {
            try await cheerRef(postID, userID).setData(["createdAt": FieldValue.serverTimestamp()])
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    public func removeCheer(_ postID: String, userID: String) async throws {
        do {
            try await cheerRef(postID, userID).delete()
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    public func cheerers(of postID: String, limit: Int) async throws -> [CommunityProfile] {
        do {
            let cheers = try await firestore.collection(C.feed).document(postID).collection(C.cheers)
                .order(by: "createdAt", descending: true)
                .limit(to: limit)
                .getDocuments()
            let ids = cheers.documents.map(\.documentID)
            var profiles: [String: CommunityProfile] = [:]
            // `in` takes at most 30 values.
            for start in stride(from: 0, to: ids.count, by: 30) {
                let chunk = Array(ids[start..<min(start + 30, ids.count)])
                let snapshot = try await firestore.collection(C.publicProfiles)
                    .whereField(FieldPath.documentID(), in: chunk)
                    .getDocuments()
                for document in snapshot.documents {
                    if let profile = try? mapper.decodeProfile(document.data(), documentID: document.documentID) {
                        profiles[document.documentID] = profile
                    }
                }
            }
            return ids.compactMap { profiles[$0] }
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    public func posts(by authorID: String, limit: Int) async throws -> [FeedPost] {
        do {
            let snapshot = try await firestore.collection(C.feed)
                .whereField(K.authorID, isEqualTo: authorID)
                .whereField(K.status, isEqualTo: FeedPost.Status.visible.rawValue)
                .order(by: K.createdAt, descending: true)
                .limit(to: limit)
                .getDocuments()
            return Self.decode(snapshot.documents, mapper: mapper)
        } catch {
            throw FirestoreCommunityService.translate(error)
        }
    }

    // MARK: - Private

    private func visiblePosts(limit: Int) -> Query {
        firestore.collection(C.feed)
            .whereField(K.status, isEqualTo: FeedPost.Status.visible.rawValue)
            .order(by: K.createdAt, descending: true)
            .order(by: FieldPath.documentID(), descending: true)
            .limit(to: limit)
    }

    private func cheerRef(_ postID: String, _ userID: String) -> DocumentReference {
        firestore.collection(C.feed).document(postID).collection(C.cheers).document(userID)
    }

    /// A post that fails to decode is skipped, not fatal: one bad
    /// document must not blank the whole feed.
    private static func decode(_ documents: [QueryDocumentSnapshot], mapper: CommunityFirestoreMapper) -> [FeedPost] {
        documents.compactMap { try? mapper.decodePost($0.data(with: .estimate), documentID: $0.documentID) }
    }
}
