import Foundation

/// Strict `YYYY-MM-DD` parsing and formatting, anchored at midnight
/// UTC.
///
/// FX rates are published per calendar day, so the ISO date is the
/// identity of a snapshot: it keys the on-disk cache, names the
/// upstream CDN document, and decides whether a cached snapshot is
/// still the one the caller asked for. Parsing has to agree exactly
/// across all three, which is why it lives in one place rather than
/// as a `DateFormatter` per call site.
///
/// This used to be `FXSnapshotMapper`, which also decoded Firestore
/// documents from `/fx/{date}`. That collection had a single writer,
/// the `fxRefresh` Cloud Function, and C89.5 replaced it with a
/// direct CDN fetch — so the decoding half lost its only caller and
/// was removed, taking the `FirebaseFirestore` import with it.
public enum FXISODate {

    /// Parses a `YYYY-MM-DD` string into a `Date` at midnight UTC.
    ///
    /// We pre-filter with a regex because `DateFormatter` with the
    /// `"yyyy-MM-dd"` pattern is permissive even at `isLenient = false`
    /// — it would accept `"26-04-2026"` as year 26, day 2026 of month 4
    /// rolling over into the future. The regex pin makes sure only
    /// strictly four-digit-year, two-digit-month, two-digit-day
    /// strings ever reach the formatter.
    public static func parse(_ string: String) -> Date? {
        guard isoDateRegex.firstMatch(
            in: string,
            range: NSRange(string.startIndex..., in: string)
        ) != nil else {
            return nil
        }
        return isoDateFormatter.date(from: string)
    }

    /// Formats a `Date` into `YYYY-MM-DD` (UTC). Mirrors `parse`, so a
    /// round-trip is lossless.
    public static func format(_ date: Date) -> String {
        isoDateFormatter.string(from: date)
    }

    // MARK: - Helpers

    private static let isoDateRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)
    }()

    private static let isoDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()
}
