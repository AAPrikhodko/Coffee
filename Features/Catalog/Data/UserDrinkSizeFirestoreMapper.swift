import Foundation
import FirebaseFirestore

/// Pure encoder/decoder between `UserDrinkSize` and the Firestore
/// document shape stored at `/users/{uid}/drinkSizes/{id}`.
///
/// Storage shape
/// -------------
///
/// ```text
/// {
///   volumeML:  350
///   createdAt: Timestamp
/// }
/// ```
///
/// `id` is the document path's last segment (the user-drink-size's
/// UUID). We do not redundantly store it inside the document — the
/// document path already conveys it and a duplicated id would just
/// be a write-time integrity hazard.
public struct UserDrinkSizeFirestoreMapper: Sendable {

    public init() {}

    public enum FieldKey {
        public static let volumeML  = "volumeML"
        public static let createdAt = "createdAt"
    }

    public enum DecodeError: Error, Equatable {
        case missingField(String)
        case invalidID(String)
    }

    // MARK: - Encode

    public func encode(_ size: UserDrinkSize) -> [String: Any] {
        [
            FieldKey.volumeML: size.volumeML,
            FieldKey.createdAt: Timestamp(date: size.createdAt)
        ]
    }

    // MARK: - Decode

    public func decode(_ data: [String: Any], id: String) throws -> UserDrinkSize {
        guard let uuid = UUID(uuidString: id) else {
            throw DecodeError.invalidID(id)
        }
        let volumeML = try Self.requireInt(data, key: FieldKey.volumeML)
        let createdAt = try Self.requireDate(data, key: FieldKey.createdAt)
        return UserDrinkSize(
            id: uuid,
            volumeML: volumeML,
            createdAt: createdAt
        )
    }

    private static func requireInt(_ data: [String: Any], key: String) throws -> Int {
        // Firestore decodes numeric fields as `Int64` in Swift; accept
        // both `Int` and `Int64` so emulator/test fixtures that round-
        // trip through Foundation's plain `Int` keep working.
        if let value = data[key] as? Int { return value }
        if let value = data[key] as? Int64 { return Int(value) }
        if let value = data[key] as? NSNumber { return value.intValue }
        throw DecodeError.missingField(key)
    }

    private static func requireDate(_ data: [String: Any], key: String) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodeError.missingField(key)
    }
}
