import Foundation
import FirebaseFirestore

/// Pure encoder/decoder between `UserPlaceType` and the Firestore
/// document shape stored at `/users/{uid}/placeTypes/{id}`.
///
/// Storage shape
/// -------------
///
/// ```text
/// {
///   name:      "Beach kiosk"
///   emoji:     "🏖️"
///   createdAt: Timestamp
/// }
/// ```
///
/// `id` is the document path's last segment (the user-place-type's
/// UUID). We do not redundantly store it inside the document — the
/// document path already conveys it and a duplicated id would just
/// be a write-time integrity hazard.
public struct UserPlaceTypeFirestoreMapper: Sendable {

    public init() {}

    public enum FieldKey {
        public static let name      = "name"
        public static let emoji     = "emoji"
        public static let createdAt = "createdAt"
    }

    public enum DecodeError: Error, Equatable {
        case missingField(String)
        case invalidID(String)
    }

    // MARK: - Encode

    public func encode(_ type: UserPlaceType) -> [String: Any] {
        [
            FieldKey.name: type.name,
            FieldKey.emoji: type.emoji,
            FieldKey.createdAt: Timestamp(date: type.createdAt)
        ]
    }

    // MARK: - Decode

    public func decode(_ data: [String: Any], id: String) throws -> UserPlaceType {
        guard let uuid = UUID(uuidString: id) else {
            throw DecodeError.invalidID(id)
        }
        let name = try Self.requireString(data, key: FieldKey.name)
        let emoji = try Self.requireString(data, key: FieldKey.emoji)
        let createdAt = try Self.requireDate(data, key: FieldKey.createdAt)
        return UserPlaceType(
            id: uuid,
            name: name,
            emoji: emoji,
            createdAt: createdAt
        )
    }

    private static func requireString(_ data: [String: Any], key: String) throws -> String {
        guard let value = data[key] as? String else {
            throw DecodeError.missingField(key)
        }
        return value
    }

    private static func requireDate(_ data: [String: Any], key: String) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodeError.missingField(key)
    }
}
