import Foundation
import FirebaseFirestore

/// Production `FXService` backed by Cloud Firestore.
///
/// Reads snapshots written by the `fxRefresh` Cloud Function out of
/// `/fx/{date}`. The collection is global (not user-scoped) — every
/// signed-in user sees the same rates, and security rules grant
/// read-only access (`allow read: if request.auth != null`).
///
/// Offline behaviour
/// -----------------
///
/// Firestore's persistent cache (configured in `CoffeeApp.init` to
/// 100 MiB) transparently serves recent snapshots when the device
/// is offline. Callers don't need a separate caching layer; the
/// SDK's `getDocument(source: .default)` semantics fall through
/// from network → cache automatically.
///
/// Querying for "latest" uses `order(by:date, descending:).limit(1)`
/// rather than fishing for "today's" document directly: this works
/// across weekends/holidays where today's `/fx/{today}` doesn't
/// exist yet, and across timezone boundaries where the user's
/// "today" may be a day ahead/behind UTC.
public final class FirestoreFXService: FXService, @unchecked Sendable {

    // MARK: - Constants

    private static let collectionName = "fx"

    // MARK: - Dependencies

    private let firestore: Firestore
    private let mapper: FXSnapshotMapper

    // MARK: - Init

    /// - Parameter firestore: Defaults to the shared `Firestore`
    ///   instance. Tests against the emulator inject a configured
    ///   instance pointing at `localhost:8080`.
    /// - Parameter mapper: Defaults to a fresh mapper. Stateless —
    ///   exposed for tests.
    public init(
        firestore: Firestore = .firestore(),
        mapper: FXSnapshotMapper = FXSnapshotMapper()
    ) {
        self.firestore = firestore
        self.mapper = mapper
    }

    // MARK: - FXService

    public func latestSnapshot() async throws -> FXSnapshot {
        let collection = firestore.collection(Self.collectionName)
        let snapshot: QuerySnapshot
        do {
            snapshot = try await collection
                .order(by: FXSnapshotMapper.FieldKey.date, descending: true)
                .limit(to: 1)
                .getDocuments()
        } catch {
            throw Self.translate(error)
        }

        guard let document = snapshot.documents.first else {
            throw FXServiceError.notFound
        }

        do {
            return try mapper.decode(document.data(), documentID: document.documentID)
        } catch let error as FXSnapshotMapper.DecodingError {
            throw FXServiceError.invalidData(Self.fieldPath(for: error))
        } catch {
            throw FXServiceError.underlying(error)
        }
    }

    public func fetchSnapshot(forISODate isoDate: String) async throws -> FXSnapshot {
        let docRef = firestore.collection(Self.collectionName).document(isoDate)
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await docRef.getDocument()
        } catch {
            throw Self.translate(error)
        }

        guard snapshot.exists, let data = snapshot.data() else {
            throw FXServiceError.notFound
        }

        do {
            return try mapper.decode(data, documentID: snapshot.documentID)
        } catch let error as FXSnapshotMapper.DecodingError {
            throw FXServiceError.invalidData(Self.fieldPath(for: error))
        } catch {
            throw FXServiceError.underlying(error)
        }
    }

    // MARK: - Error mapping

    private static func translate(_ error: Error) -> FXServiceError {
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
            return .offline
        default:
            return .underlying(error)
        }
    }

    private static func fieldPath(for error: FXSnapshotMapper.DecodingError) -> String {
        switch error {
        case .missingOrInvalidField(let path):
            return path
        case .invalidISODate(let value):
            return "date(\(value))"
        case .invalidDecimal(let field, let value):
            return "\(field)(\(value))"
        }
    }
}
