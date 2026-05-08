import Foundation

/// Pure CSV serialiser for the C50 export feature.
///
/// Renders a `[Record]` slice to an RFC 4180-compliant CSV string. Used
/// by the records sheet's share button (`ShareLink` → `ChartsCSVDocument`)
/// to hand the user a machine-parseable copy of the records they're
/// currently looking at.
///
/// ## Format decisions (locked in C50 kickoff)
///
/// - **Header on English.** CSV is data interchange, not display copy —
///   localised column names break Excel pivots, AppleScript imports,
///   and any downstream "import from CSV" workflow that pins on column
///   names. A spreadsheet user in Russia opens the file in Numbers RU
///   and still sees `Date, Time, DrinkType, …` — a one-time mental
///   tax in exchange for permanent machine-portability.
///
/// - **Locale-independent values.** Decimal separator is always `.`,
///   currency code is the bare ISO 4217 string ("RUB", not "₽"),
///   country code is the bare ISO 3166-1 alpha-2 ("RU", not the
///   localised name). The `Currency` column lets the user reconstruct
///   any locale-specific formatting downstream.
///
/// - **Date/time in the user's calendar.** Two columns: `Date`
///   (`yyyy-MM-dd`) + `Time` (`HH:mm:ss`), formatted via the
///   `calendar` argument the VM threads in (gregorian, user TZ).
///   This mirrors what the user reads in the records sheet
///   ("28 Apr · 14:32"). UTC datetime would surprise users at
///   day boundaries (a 23:00 entry in Moscow would land on the
///   previous day in UTC export).
///
/// - **RFC 4180 escaping.** Fields containing `,`, `"`, `\r`, or
///   `\n` are wrapped in double-quotes; internal `"` doubled
///   (`""`). Newlines inside `Notes` are preserved literally —
///   compliant CSV readers (Excel, Numbers, Google Sheets) parse
///   them correctly.
///
/// - **CRLF line endings.** RFC 4180 strict — same readers tolerate
///   LF too, but CRLF maximises Windows-Excel compatibility, which
///   is the main breakage path.
///
/// - **UTF-8 BOM.** Excel-on-Windows treats UTF-8 CSVs as Latin-1
///   without the BOM, mangling Cyrillic / accented characters.
///   Numbers / Google Sheets ignore the BOM cleanly. The BOM is
///   prepended in `format(...)`.
///
/// ## Columns (11)
///
/// 1. `Date` — `yyyy-MM-dd` in the user's calendar.
/// 2. `Time` — `HH:mm:ss`.
/// 3. `DrinkType` — localised display name (system catalog →
///    `displayName`; custom drinks → user-typed `name`; unknown
///    fallback → the raw `drinkTypeID`).
/// 4. `DrinkSizeML` — int millilitres from the catalog (empty when
///    the size id is missing from both system + custom sources;
///    happens for legacy data after a catalog id rename).
/// 5. `Price` — decimal with two fractional digits, `.` separator.
/// 6. `Currency` — ISO 4217 code, uppercased.
/// 7. `Place` — `place.name` when present; otherwise the first
///    comma-separated chunk of `place.address` (mirrors
///    `Location.Place.displayTitle`).
/// 8. `City` — `place.cityName` or empty.
/// 9. `Country` — `place.countryCode` (ISO 3166-1 alpha-2,
///    uppercased) or empty.
/// 10. `Rating` — 1–5 or empty.
/// 11. `Notes` — raw user text, RFC 4180 escaped.
public enum ChartsCSVExporter {

    /// Stable column order used by both `format(...)` and tests.
    /// Matters for downstream consumers who pin on column index
    /// rather than header name (some legacy import scripts do).
    public static let columns: [String] = [
        "Date", "Time", "DrinkType", "DrinkSizeML",
        "Price", "Currency", "Place", "City", "Country",
        "Rating", "Notes"
    ]

    /// UTF-8 BOM scalar prepended to the output. See type-doc for
    /// the Excel-on-Windows rationale.
    public static let utf8BOM: String = "\u{FEFF}"

    /// Renders `records` to an RFC 4180 CSV string.
    ///
    /// - Parameters:
    ///   - records: Records to export, in the order the user sees
    ///     them in the records sheet (newest-first). Order is
    ///     preserved — `format` does not re-sort.
    ///   - catalogs: System drink-type / size catalog. Drives
    ///     `DrinkType` display names and `DrinkSizeML` lookups.
    ///   - customDrinkTypes: User's custom drink types. Resolved
    ///     by matching `record.drinkTypeID` against the UUID
    ///     string of each custom type.
    ///   - customDrinkSizes: User's custom drink sizes. Same
    ///     UUID-string match as drink types.
    ///   - calendar: Calendar used to format `Date` / `Time`. The
    ///     VM threads in its own gregorian calendar in user TZ.
    ///   - includeBOM: When `true` (default) the output begins
    ///     with the UTF-8 BOM. Tests pass `false` for cleaner
    ///     string comparisons.
    /// - Returns: The full CSV document as a single `String`.
    public static func format(
        records: [Record],
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType] = [],
        customDrinkSizes: [UserDrinkSize] = [],
        calendar: Calendar,
        includeBOM: Bool = true
    ) -> String {
        let dateFormatter = makeFormatter(format: "yyyy-MM-dd", calendar: calendar)
        let timeFormatter = makeFormatter(format: "HH:mm:ss", calendar: calendar)

        var output = ""
        if includeBOM { output.append(utf8BOM) }

        // Header row — column names are bare identifiers (no commas
        // or special characters), so we can join without per-cell
        // escaping. Kept consistent with `columns` so re-ordering
        // there flows through automatically.
        output.append(columns.joined(separator: ","))
        output.append("\r\n")

        for record in records {
            let cells = makeCells(
                for: record,
                catalogs: catalogs,
                customDrinkTypes: customDrinkTypes,
                customDrinkSizes: customDrinkSizes,
                dateFormatter: dateFormatter,
                timeFormatter: timeFormatter
            )
            output.append(cells.map(csvEscape).joined(separator: ","))
            output.append("\r\n")
        }

        return output
    }

    // MARK: - Cells

    /// Materialises one record into the 11 raw (unescaped) field
    /// strings, in `columns` order. Escaping happens at the
    /// `format` boundary so this stays plain `String`.
    private static func makeCells(
        for record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize],
        dateFormatter: DateFormatter,
        timeFormatter: DateFormatter
    ) -> [String] {

        let dateString = dateFormatter.string(from: record.date)
        let timeString = timeFormatter.string(from: record.date)
        let drinkTypeName = drinkTypeDisplayName(
            record: record,
            catalogs: catalogs,
            customDrinkTypes: customDrinkTypes
        )
        let drinkSizeML = drinkSizeMLString(
            record: record,
            catalogs: catalogs,
            customDrinkSizes: customDrinkSizes
        )
        let priceString = formatPrice(record.price.amount)
        let currencyCode = record.price.currencyCode.uppercased()
        let placeText = placeDisplayName(record.place)
        let cityText = record.place.cityName ?? ""
        let countryText = (record.place.countryCode ?? "").uppercased()
        let ratingText = record.rating.map(String.init) ?? ""
        let notesText = record.notes ?? ""

        return [
            dateString,
            timeString,
            drinkTypeName,
            drinkSizeML,
            priceString,
            currencyCode,
            placeText,
            cityText,
            countryText,
            ratingText,
            notesText
        ]
    }

    // MARK: - Resolvers

    /// Resolves `record.drinkTypeID` to a user-facing name, with
    /// three fallback layers: custom drink type → system catalog
    /// → raw id. The raw-id fallback handles legacy data where a
    /// catalog id was renamed/removed; the user still sees
    /// *something* in the cell rather than a silent blank.
    private static func drinkTypeDisplayName(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType]
    ) -> String {
        if let custom = customDrinkTypes.first(where: { $0.id.uuidString == record.drinkTypeID }) {
            return custom.name
        }
        if let system = catalogs.drinkType(id: record.drinkTypeID) {
            return system.displayName
        }
        return record.drinkTypeID
    }

    /// Resolves `record.drinkSizeID` to its volume in millilitres.
    /// Returns an empty cell when both lookups miss — same legacy-
    /// rename rationale as `drinkTypeDisplayName`. Custom sizes are
    /// keyed on UUID string (mirrors how `ChartsViewModel` builds
    /// its `ChartsResolver`).
    private static func drinkSizeMLString(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkSizes: [UserDrinkSize]
    ) -> String {
        if let custom = customDrinkSizes.first(where: { $0.id.uuidString == record.drinkSizeID }) {
            return String(custom.volumeML)
        }
        if let system = catalogs.drinkSize(id: record.drinkSizeID) {
            return String(system.volumeML)
        }
        return ""
    }

    /// Mirrors `Location.Place.displayTitle` so the CSV's `Place`
    /// column reads identically to what the user sees in the
    /// records sheet rows. `name` wins; otherwise the first
    /// comma-separated chunk of `address` is used; otherwise the
    /// raw address. Empty `Place` only when the record has no
    /// place metadata at all (defensive — current schema requires
    /// a place, but we don't want a CSV crash for legacy data).
    private static func placeDisplayName(_ place: Location.Place) -> String {
        if let name = place.name, !name.isEmpty {
            return name
        }
        let firstChunk = place.address
            .split(separator: ",", maxSplits: 1)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        if let firstChunk, !firstChunk.isEmpty {
            return firstChunk
        }
        return place.address
    }

    // MARK: - Formatters

    /// Decimal formatter with locale-independent `.` separator and
    /// exactly two fractional digits. Built fresh per record (cost
    /// is negligible — `NumberFormatter` init is microseconds).
    /// `.posix` locale guarantees `.` regardless of user's locale.
    private static func formatPrice(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = false
        return formatter.string(from: amount as NSDecimalNumber) ?? "0.00"
    }

    /// Date formatter pinned to en_US_POSIX so the format string
    /// is literal (`yyyy-MM-dd` / `HH:mm:ss`) regardless of the
    /// user's locale calendar quirks. The argument calendar still
    /// dictates day/month boundaries — we just want stable token
    /// rendering on top.
    private static func makeFormatter(format: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }

    // MARK: - Escaping

    /// RFC 4180 field escape. Wraps the field in double-quotes if
    /// it contains a comma, double-quote, CR, or LF; doubles any
    /// internal double-quotes; otherwise returns the field as-is.
    /// Empty strings are returned bare (`""` would also be valid
    /// per spec but reads cleaner unquoted).
    static func csvEscape(_ field: String) -> String {
        let needsQuoting = field.contains(",")
            || field.contains("\"")
            || field.contains("\r")
            || field.contains("\n")
        if !needsQuoting { return field }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
