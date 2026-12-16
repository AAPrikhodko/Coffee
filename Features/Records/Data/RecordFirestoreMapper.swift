import Foundation
import FirebaseFirestore

/// Pure encoder/decoder between `Record` and the dictionary shape
/// Firestore stores documents in.
///
/// Why pull mapping out of the repository
/// ---------------------------------------
///
/// `FirestoreRecordRepository` wires together SDK-specific glue
/// (collection refs, snapshot listeners, error mapping). The actual
/// translation between domain values and on-the-wire shape is pure
/// data manipulation — easy to test in isolation, no emulator
/// required. Keeping it here:
///
/// 1. Lets us cover every edge case (lowercased currency codes,
///    out-of-range ratings, missing optional fields, legacy keys)
///    with fast unit tests.
/// 2. Makes the storage shape an explicit, reviewable artefact
///    rather than something implicit in the repository.
/// 3. Prepares the ground for `migrate(_:)` helpers in future
///    schema versions — mapping is already a first-class type.
///
/// Storage shape
/// -------------
///
/// Firestore documents under `/users/{uid}/records/{recordID}`:
///
/// ```text
/// {
///   userID:        "<uid>"
///   drinkTypeID:   "americano"
///   drinkSizeID:   "ml250"
///   priceAmount:   "3.45"               (string for Decimal precision)
///   priceCurrency: "USD"
///   date:          Timestamp
///   place: {
///     id:           "<UUID>"
///     name:         "Monmouth Coffee"  (optional)
///     coordinates:  GeoPoint            (Firestore native)
///     address:      "27 Monmouth St…"
///     cityName:     "London"            (optional)
///     countryCode:  "GB"                (optional, ISO alpha-2)
///     placeTypeID:  "cafe"
///   }
///   rating:        4                    (optional)
///   notes:         "loved it"           (optional)
///   createdAt:     Timestamp
///   updatedAt:     Timestamp
///   photoURLs:     ["https://..."]      (optional, [] when omitted)
/// }
/// ```
///
/// Notes on representation
/// -----------------------
///
/// - **`priceAmount` is a string, not a number.** Firestore stores
///   numeric fields as 64-bit doubles, which would round-trip $0.10
///   as `0.09999999...`. Storing the canonical decimal representation
///   in a string preserves user input verbatim. We pay for it once
///   on read by parsing back into `Decimal`. Sorting by amount in
///   queries is fine since the strings are zero-padded by `Decimal`'s
///   stable description, and we only ever sort within a single
///   currency anyway (FX layer normalises before aggregation).
///
/// - **Coordinates use `GeoPoint`.** Firestore's native geo type
///   keeps the door open for `whereField(in:)`-style geo queries
///   (within bounding box, nearest-N) we'll want for the GeoMap tab
///   in Phase 3.
///
/// - **Place is nested, not a sub-document.** A record's place
///   never exists independently of the record (see `Record.swift`
///   for the rationale), so denormalising it inline keeps each
///   record a single-document read.
public struct RecordFirestoreMapper: Sendable {

    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    // MARK: - Field keys (single source of truth, used by writes + queries)

    public enum FieldKey {
        public static let userID        = "userID"
        public static let drinkTypeID   = "drinkTypeID"
        public static let drinkSizeID   = "drinkSizeID"
        public static let priceAmount   = "priceAmount"
        public static let priceCurrency = "priceCurrency"
        public static let date          = "date"
        public static let place         = "place"
        public static let rating        = "rating"
        public static let notes         = "notes"
        public static let createdAt     = "createdAt"
        public static let updatedAt     = "updatedAt"
        public static let photoURLs     = "photoURLs"
        /// C143: the hour on this phone when saved, so the server can
        /// tell "morning" from "evening" without knowing time zones.
        public static let localHour     = "localHour"
        /// C136 / 2026-12-16: `{enabled: false}` keeps the record out
        /// of the feed. Written only then, so other records keep their
        /// shape.
        public static let share         = "share"
        public static let shareEnabled  = "enabled"
    }

    public enum PlaceKey {
        public static let id           = "id"
        public static let name         = "name"
        public static let coordinates  = "coordinates"
        public static let address      = "address"
        public static let cityName     = "cityName"
        public static let countryCode  = "countryCode"
        public static let placeTypeID  = "placeTypeID"
        public static let mapItemID    = "mapItemID"
    }

    // MARK: - Encoding

    /// Builds the dictionary form of a record, ready to hand to
    /// `DocumentReference.setData(_:)`. The document id is *not*
    /// included — Firestore stores it as the document path, and the
    /// repository sets it via `collection.document(record.id)`.
    public func encode(_ record: Record) -> [String: Any] {
        var dict: [String: Any] = [
            FieldKey.userID: record.userID,
            FieldKey.drinkTypeID: record.drinkTypeID,
            FieldKey.drinkSizeID: record.drinkSizeID,
            FieldKey.priceAmount: Self.canonicalString(for: record.price.amount),
            FieldKey.priceCurrency: record.price.currencyCode,
            FieldKey.date: Timestamp(date: record.date),
            FieldKey.place: encodePlace(record.place),
            FieldKey.createdAt: Timestamp(date: record.createdAt),
            FieldKey.updatedAt: Timestamp(date: record.updatedAt),
            FieldKey.localHour: calendar.component(.hour, from: record.date),
        ]
        if let rating = record.rating { dict[FieldKey.rating] = rating }
        if let notes = record.notes { dict[FieldKey.notes] = notes }
        // Only emit `photoURLs` when there's at least one — keeps
        // the on-the-wire shape of pre-C36 records unchanged for
        // any record that has no photos (the vast majority on Free).
        if !record.photoURLs.isEmpty { dict[FieldKey.photoURLs] = record.photoURLs }
        if !record.sharesToFeed { dict[FieldKey.share] = [FieldKey.shareEnabled: false] }
        return dict
    }

    private func encodePlace(_ place: Location.Place) -> [String: Any] {
        var dict: [String: Any] = [
            PlaceKey.id: place.id.uuidString,
            PlaceKey.coordinates: GeoPoint(
                latitude: place.coordinates.latitude,
                longitude: place.coordinates.longitude
            ),
            PlaceKey.address: place.address,
            PlaceKey.placeTypeID: place.placeTypeID,
        ]
        if let name = place.name { dict[PlaceKey.name] = name }
        if let cityName = place.cityName { dict[PlaceKey.cityName] = cityName }
        if let countryCode = place.countryCode { dict[PlaceKey.countryCode] = countryCode }
        if let mapItemID = place.mapItemID { dict[PlaceKey.mapItemID] = mapItemID }
        return dict
    }

    // MARK: - Decoding

    /// Errors thrown by `decode(_:id:)`. `RecordRepository` wraps these
    /// into `RecordRepositoryError.underlying(_)` before surfacing to
    /// callers — the repo is the layer that owns the public error
    /// surface, the mapper just reports parsing failures faithfully.
    public enum DecodingError: Error, Equatable {
        /// Required field missing or wrong type. The associated value
        /// is the field path (e.g. `"place.address"`) so logs point
        /// straight at the offending document.
        case missingOrInvalidField(String)
        /// Document id is not a valid UUID. Firestore stores it as
        /// the document path; we mirror it into `Record.id`.
        case invalidDocumentID(String)
    }

    /// Reads a Firestore dictionary back into a `Record`.
    ///
    /// - Parameter data: The dictionary form, typically the result of
    ///   `documentSnapshot.data()`.
    /// - Parameter id: The document path's last component. Becomes
    ///   `Record.id`.
    public func decode(_ data: [String: Any], id: String) throws -> Record {
        guard let recordID = UUID(uuidString: id) else {
            throw DecodingError.invalidDocumentID(id)
        }

        let userID = try Self.requireString(data, key: FieldKey.userID)
        let drinkTypeID = try Self.requireString(data, key: FieldKey.drinkTypeID)
        let drinkSizeID = try Self.requireString(data, key: FieldKey.drinkSizeID)
        let priceAmount = try Self.requireDecimal(data, key: FieldKey.priceAmount)
        let priceCurrency = try Self.requireString(data, key: FieldKey.priceCurrency)
        let date = try Self.requireDate(data, key: FieldKey.date)
        let placeData = try Self.requireDict(data, key: FieldKey.place)
        let place = try decodePlace(placeData)
        let createdAt = try Self.requireDate(data, key: FieldKey.createdAt)
        let updatedAt = try Self.requireDate(data, key: FieldKey.updatedAt)
        let rating = data[FieldKey.rating] as? Int
        let notes = data[FieldKey.notes] as? String
        // Pre-C36 records simply lack the field — `[]` is the right
        // backwards-compatible default. We also tolerate Firestore's
        // older `[Any]` boxing by filtering to strings, so a stray
        // bad entry never blocks the whole record decode.
        let photoURLs: [String] = (data[FieldKey.photoURLs] as? [Any])?.compactMap { $0 as? String } ?? []
        let share = data[FieldKey.share] as? [String: Any]
        let sharesToFeed = (share?[FieldKey.shareEnabled] as? Bool) != false

        return Record(
            id: recordID,
            userID: userID,
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: priceAmount, currencyCode: priceCurrency),
            date: date,
            place: place,
            rating: rating,
            notes: notes,
            createdAt: createdAt,
            updatedAt: updatedAt,
            photoURLs: photoURLs,
            sharesToFeed: sharesToFeed
        )
    }

    private func decodePlace(_ data: [String: Any]) throws -> Location.Place {
        let idString = try Self.requireString(data, key: PlaceKey.id, parent: FieldKey.place)
        guard let placeID = UUID(uuidString: idString) else {
            throw DecodingError.missingOrInvalidField("\(FieldKey.place).\(PlaceKey.id)")
        }
        let geo = try Self.requireGeoPoint(data, key: PlaceKey.coordinates, parent: FieldKey.place)
        let address = try Self.requireString(data, key: PlaceKey.address, parent: FieldKey.place)
        let placeTypeID = try Self.requireString(data, key: PlaceKey.placeTypeID, parent: FieldKey.place)
        let name = data[PlaceKey.name] as? String
        let cityName = data[PlaceKey.cityName] as? String
        let countryCode = data[PlaceKey.countryCode] as? String
        let mapItemID = data[PlaceKey.mapItemID] as? String

        return Location.Place(
            id: placeID,
            name: name,
            coordinates: Location.Coordinates(
                latitude: geo.latitude,
                longitude: geo.longitude
            ),
            address: address,
            cityName: cityName,
            countryCode: countryCode,
            placeTypeID: placeTypeID,
            mapItemID: mapItemID
        )
    }

    // MARK: - Field helpers

    private static func path(_ parent: String?, _ key: String) -> String {
        parent.map { "\($0).\(key)" } ?? key
    }

    private static func requireString(
        _ data: [String: Any],
        key: String,
        parent: String? = nil
    ) throws -> String {
        guard let value = data[key] as? String else {
            throw DecodingError.missingOrInvalidField(path(parent, key))
        }
        return value
    }

    private static func requireDict(
        _ data: [String: Any],
        key: String,
        parent: String? = nil
    ) throws -> [String: Any] {
        guard let value = data[key] as? [String: Any] else {
            throw DecodingError.missingOrInvalidField(path(parent, key))
        }
        return value
    }

    private static func requireDate(
        _ data: [String: Any],
        key: String,
        parent: String? = nil
    ) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodingError.missingOrInvalidField(path(parent, key))
    }

    private static func requireGeoPoint(
        _ data: [String: Any],
        key: String,
        parent: String? = nil
    ) throws -> GeoPoint {
        guard let value = data[key] as? GeoPoint else {
            throw DecodingError.missingOrInvalidField(path(parent, key))
        }
        return value
    }

    /// Reads either a string ("3.45") or a number (in case a future
    /// migration moves to native numeric storage) and returns it as
    /// a `Decimal`. The string path is the canonical one — see the
    /// type-level docs for why.
    private static func requireDecimal(
        _ data: [String: Any],
        key: String,
        parent: String? = nil
    ) throws -> Decimal {
        if let stringValue = data[key] as? String,
           let decimal = Decimal(string: stringValue, locale: Locale(identifier: "en_US_POSIX")) {
            return decimal
        }
        if let doubleValue = data[key] as? Double {
            return Decimal(doubleValue)
        }
        if let intValue = data[key] as? Int {
            return Decimal(intValue)
        }
        throw DecodingError.missingOrInvalidField(path(parent, key))
    }

    /// Decimal's `description` is locale-independent and lossless,
    /// which is exactly what we need on the wire. Using
    /// `String(describing:)` rather than `formatted()` matters here —
    /// `formatted()` would localise the separator.
    private static func canonicalString(for amount: Decimal) -> String {
        var copy = amount
        return NSDecimalString(&copy, Locale(identifier: "en_US_POSIX"))
    }
}
