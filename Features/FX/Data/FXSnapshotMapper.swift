import Foundation
import FirebaseFirestore

/// Pure decoder between a Firestore document at `/fx/{date}` and
/// `FXSnapshot`. The mirror image of `functions/src/fx/snapshot.ts`
/// in TypeScript-land — they must stay in lockstep.
///
/// Storage shape (kept in sync with the Cloud Function):
///
/// ```text
/// {
///   date:       "2026-04-26"             (string, ISO date, == doc id)
///   base:       "EUR"                     (string, ISO 4217)
///   fetchedAt:  Timestamp
///   source:     "frankfurter.dev"
///   rates: {
///     "USD": "1.0825",                   (string for Decimal precision)
///     "GBP": "0.8612",
///     ...
///   }
/// }
/// ```
///
/// The mapper intentionally has no `encode(_:)` — clients only ever
/// read this collection. Writes are the exclusive domain of the
/// Cloud Function, which matches the `firestore.rules` posture
/// (`allow read: if request.auth != null; allow write: if false;`).
public struct FXSnapshotMapper: Sendable {

    public init() {}

    public enum FieldKey {
        public static let date      = "date"
        public static let base      = "base"
        public static let fetchedAt = "fetchedAt"
        public static let source    = "source"
        public static let rates     = "rates"
    }

    /// Decoding failure modes. Repository code wraps these into
    /// `FXServiceError.invalidData` before surfacing to the UI —
    /// the field path lands in logs, the user sees a generic copy.
    public enum DecodingError: Error, Equatable {
        /// Required field missing or wrong type. Associated value is
        /// the field path, dotted for nested fields (e.g.
        /// `"rates.USD"`).
        case missingOrInvalidField(String)
        /// `date` field doesn't parse as `YYYY-MM-DD`.
        case invalidISODate(String)
        /// A rate value is present but doesn't parse as `Decimal`.
        case invalidDecimal(field: String, value: String)
    }

    /// Reads a Firestore document body into a snapshot.
    ///
    /// - Parameter data: Result of `documentSnapshot.data()`.
    /// - Parameter documentID: The document's id (its ISO date).
    ///   We don't trust the in-document `date` field on its own —
    ///   the document path is the source of truth, and we use the
    ///   in-document field only for cross-validation.
    public func decode(_ data: [String: Any], documentID: String) throws -> FXSnapshot {
        guard let dateFromID = Self.parseISODate(documentID) else {
            throw DecodingError.invalidISODate(documentID)
        }

        // Cross-check: the in-document `date` field must match the
        // document id. If they ever diverge it means a bug in the
        // Cloud Function or someone hand-edited a document; either
        // way we'd rather fail loudly than serve mismatched data.
        let inDocDate = try Self.requireString(data, key: FieldKey.date)
        guard inDocDate == documentID else {
            throw DecodingError.invalidISODate("\(documentID) (mismatched in-document date \(inDocDate))")
        }

        let base = try Self.requireString(data, key: FieldKey.base)
        let source = try Self.requireString(data, key: FieldKey.source)
        let fetchedAt = try Self.requireDate(data, key: FieldKey.fetchedAt)

        guard let rawRates = data[FieldKey.rates] as? [String: Any] else {
            throw DecodingError.missingOrInvalidField(FieldKey.rates)
        }

        var rates: [String: Decimal] = [:]
        rates.reserveCapacity(rawRates.count)
        for (code, rawValue) in rawRates {
            let path = "\(FieldKey.rates).\(code)"
            let stringValue: String
            if let str = rawValue as? String {
                stringValue = str
            } else if let number = rawValue as? Double {
                // Tolerate a numeric form for forward-compat — if a
                // future migration switches the wire format we don't
                // want this client to break.
                stringValue = String(number)
            } else if let int = rawValue as? Int {
                stringValue = String(int)
            } else {
                throw DecodingError.missingOrInvalidField(path)
            }
            guard let decimal = Decimal(string: stringValue, locale: Locale(identifier: "en_US_POSIX")) else {
                throw DecodingError.invalidDecimal(field: path, value: stringValue)
            }
            rates[code.uppercased()] = decimal
        }

        return FXSnapshot(
            date: dateFromID,
            base: base,
            fetchedAt: fetchedAt,
            source: source,
            rates: rates
        )
    }

    // MARK: - Helpers

    private static let isoDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        // DateFormatter is lenient by default — `"26-04-2026"` would
        // be parsed as year-26 month-4 etc. We want a strict
        // `YYYY-MM-DD` so anything that's not exactly that shape is
        // rejected.
        formatter.isLenient = false
        return formatter
    }()

    /// Parses a `YYYY-MM-DD` string into a `Date` anchored at midnight UTC.
    /// Exposed for tests; the production caller always goes through `decode`.
    ///
    /// We pre-filter with a regex because `DateFormatter` with the
    /// `"yyyy-MM-dd"` pattern is permissive even at `isLenient = false`
    /// — it would accept `"26-04-2026"` as year 26, day 2026 of month 4
    /// rolling over into the future. The regex pin makes sure only
    /// strictly four-digit-year, two-digit-month, two-digit-day
    /// strings ever reach the formatter.
    public static func parseISODate(_ string: String) -> Date? {
        guard isoDateRegex.firstMatch(
            in: string,
            range: NSRange(string.startIndex..., in: string)
        ) != nil else {
            return nil
        }
        return isoDateFormatter.date(from: string)
    }

    private static let isoDateRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)
    }()

    /// Formats a `Date` into `YYYY-MM-DD` (UTC). Mirrors `parseISODate`
    /// so a round-trip is lossless. Used by `FirestoreFXService.fetchSnapshot`
    /// to turn a caller-provided date into a document id.
    public static func formatISODate(_ date: Date) -> String {
        isoDateFormatter.string(from: date)
    }

    private static func requireString(
        _ data: [String: Any],
        key: String
    ) throws -> String {
        guard let value = data[key] as? String else {
            throw DecodingError.missingOrInvalidField(key)
        }
        return value
    }

    private static func requireDate(
        _ data: [String: Any],
        key: String
    ) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodingError.missingOrInvalidField(key)
    }
}
