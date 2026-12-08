import Foundation
import FirebaseFirestore

/// Pure encoder/decoder between `Location.RecentPlace` and the
/// Firestore document shape stored at
/// `/users/{uid}/recentPlaces/{recentPlaceID}`.
///
/// Storage shape
/// -------------
///
/// ```text
/// {
///   place: {
///     id:           "F2D3..."        // UUID string (Place.id)
///     name:         "Blue Bottle"    // optional
///     latitude:     37.7826
///     longitude:    -122.4090
///     address:      "66 Mint St, San Francisco, CA, USA"
///     cityName:     "San Francisco"  // optional
///     countryCode:  "US"             // optional, uppercased
///     placeTypeID:  "cafe"
///   }
///   lastUsedAt: Timestamp
/// }
/// ```
///
/// Key shape: the document id matches `place.id` (a UUID string),
/// which lets us upsert without first reading the existing
/// document to find its key. Same approach as
/// `RecordFirestoreMapper`.
public struct RecentPlaceFirestoreMapper: Sendable {

    public init() {}

    public enum FieldKey {
        public static let place      = "place"
        public static let lastUsedAt = "lastUsedAt"

        public enum Place {
            public static let id          = "id"
            public static let name        = "name"
            public static let latitude    = "latitude"
            public static let longitude   = "longitude"
            public static let address     = "address"
            public static let cityName    = "cityName"
            public static let countryCode = "countryCode"
            public static let placeTypeID = "placeTypeID"
            public static let mapItemID   = "mapItemID"
        }
    }

    public enum DecodeError: Error, Equatable {
        case missingField(String)
        case invalidID(String)
    }

    // MARK: - Encode

    public func encode(_ recent: Location.RecentPlace) -> [String: Any] {
        [
            FieldKey.place: encodePlace(recent.place),
            FieldKey.lastUsedAt: Timestamp(date: recent.lastUsedAt)
        ]
    }

    public func encodePlace(_ place: Location.Place) -> [String: Any] {
        var dict: [String: Any] = [
            FieldKey.Place.id: place.id.uuidString,
            FieldKey.Place.latitude: place.coordinates.latitude,
            FieldKey.Place.longitude: place.coordinates.longitude,
            FieldKey.Place.address: place.address,
            FieldKey.Place.placeTypeID: place.placeTypeID
        ]
        if let name = place.name, !name.isEmpty {
            dict[FieldKey.Place.name] = name
        }
        if let cityName = place.cityName, !cityName.isEmpty {
            dict[FieldKey.Place.cityName] = cityName
        }
        if let countryCode = place.countryCode, !countryCode.isEmpty {
            dict[FieldKey.Place.countryCode] = countryCode
        }
        if let mapItemID = place.mapItemID {
            dict[FieldKey.Place.mapItemID] = mapItemID
        }
        return dict
    }

    // MARK: - Decode

    public func decode(_ data: [String: Any], id: String) throws -> Location.RecentPlace {
        // Document id is the place's id by convention. We accept a
        // mismatch silently — `place.id` from the embedded payload
        // wins so legacy / hand-written documents work too.
        guard let placeData = data[FieldKey.place] as? [String: Any] else {
            throw DecodeError.missingField(FieldKey.place)
        }
        let place = try decodePlace(placeData, fallbackID: id)
        let lastUsedAt = try Self.requireDate(data, key: FieldKey.lastUsedAt)
        return Location.RecentPlace(place: place, lastUsedAt: lastUsedAt)
    }

    public func decodePlace(_ data: [String: Any], fallbackID: String) throws -> Location.Place {
        let idString = (data[FieldKey.Place.id] as? String) ?? fallbackID
        guard let uuid = UUID(uuidString: idString) else {
            throw DecodeError.invalidID(idString)
        }
        guard let lat = data[FieldKey.Place.latitude] as? Double else {
            throw DecodeError.missingField(FieldKey.Place.latitude)
        }
        guard let lon = data[FieldKey.Place.longitude] as? Double else {
            throw DecodeError.missingField(FieldKey.Place.longitude)
        }
        guard let address = data[FieldKey.Place.address] as? String, !address.isEmpty else {
            throw DecodeError.missingField(FieldKey.Place.address)
        }
        guard let placeTypeID = data[FieldKey.Place.placeTypeID] as? String, !placeTypeID.isEmpty else {
            throw DecodeError.missingField(FieldKey.Place.placeTypeID)
        }
        let name = data[FieldKey.Place.name] as? String
        let cityName = data[FieldKey.Place.cityName] as? String
        let countryCode = data[FieldKey.Place.countryCode] as? String
        let mapItemID = data[FieldKey.Place.mapItemID] as? String
        return Location.Place(
            id: uuid,
            name: name?.isEmpty == true ? nil : name,
            coordinates: Location.Coordinates(latitude: lat, longitude: lon),
            address: address,
            cityName: cityName?.isEmpty == true ? nil : cityName,
            countryCode: countryCode?.isEmpty == true ? nil : countryCode,
            placeTypeID: placeTypeID,
            mapItemID: mapItemID
        )
    }

    private static func requireDate(_ data: [String: Any], key: String) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodeError.missingField(key)
    }
}
