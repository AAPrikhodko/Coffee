import Foundation

/// Everything the record-detail surface renders, resolved once from a
/// `Record` plus the catalogs its foreign keys point at.
///
/// Why a value type rather than computed properties on the view
/// ------------------------------------------------------------
///
/// The detail screen pulls from four sources — the record, the system
/// catalog, the user's custom drinks/sizes, and the current locale —
/// and every one of them has a "this id no longer resolves" branch
/// (a deleted custom drink, a retired catalog size, a malformed photo
/// URL from a legacy write). Resolving them in the view would mean
/// eight `if let` ladders in a `body` no test can reach. Here the
/// whole thing is one pure function over plain values, so the fallback
/// behaviour is pinned by unit tests and the view just prints strings.
///
/// Locale and time zone are injected rather than read from the
/// environment so tests get stable output regardless of the machine
/// running them.
public struct RecordDetailPresentation: Equatable, Sendable {

    /// Resolved drink name, or a neutral placeholder when the id
    /// belongs to a custom drink the user has since deleted.
    public let drinkName: String

    /// Locale-formatted volume ("250 ml" / "250 мл"). `nil` when the
    /// size id resolves to nothing — the view drops the separator
    /// rather than printing a dangling middle dot.
    public let sizeName: String?

    /// Price in its original currency, never converted. The detail
    /// screen is a receipt: it shows what was actually paid, not what
    /// that would be worth in the user's base currency today.
    public let priceText: String

    /// Long date plus time of consumption ("21 August 2026 at 10:32").
    public let dateText: String

    /// 1…5, or `nil` when the user skipped rating.
    public let rating: Int?

    /// Trimmed note, or `nil`. `Record` already normalises whitespace-
    /// only notes to `nil`, so a non-nil value here always has content.
    public let notes: String?

    /// Place name when the record has one (a café picked off the map),
    /// otherwise the first line of the address.
    public let placeTitle: String

    /// Full address as captured at the time of the record. May be
    /// empty for records saved offline against bare coordinates.
    public let addressText: String

    public let coordinates: Location.Coordinates

    /// Photos the carousel can actually load. Entries are dropped
    /// here rather than in the view so a bad legacy string can't
    /// produce a permanently-spinning slot in the carousel.
    public let photoURLs: [URL]

    /// Formatted timestamp of the last edit, or `nil` when the record
    /// has never been changed since it was logged. Drives the quiet
    /// "Edited …" footnote — the same intent `Record.updatedAt` was
    /// introduced for.
    public let editedAtText: String?

    public init(
        drinkName: String,
        sizeName: String?,
        priceText: String,
        dateText: String,
        rating: Int?,
        notes: String?,
        placeTitle: String,
        addressText: String,
        coordinates: Location.Coordinates,
        photoURLs: [URL],
        editedAtText: String?
    ) {
        self.drinkName = drinkName
        self.sizeName = sizeName
        self.priceText = priceText
        self.dateText = dateText
        self.rating = rating
        self.notes = notes
        self.placeTitle = placeTitle
        self.addressText = addressText
        self.coordinates = coordinates
        self.photoURLs = photoURLs
        self.editedAtText = editedAtText
    }
}

// MARK: - Building

extension RecordDetailPresentation {

    /// Writes closer together than this are treated as "never edited".
    ///
    /// `create` stamps `createdAt` and `updatedAt` from the same clock
    /// read, so in practice they're identical and any comparison would
    /// do. The tolerance guards the case where a future backend sets
    /// them from two separate server timestamps a few milliseconds
    /// apart — without it every record in the app would wear an
    /// "Edited" badge from the moment it was saved.
    static let editedToleranceSeconds: TimeInterval = 1

    public static func make(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize],
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> RecordDetailPresentation {
        let drinkChoice = DrinkTypeChoice.resolve(
            id: record.drinkTypeID,
            systemCatalog: catalogs,
            customDrinkTypes: customDrinkTypes
        )
        let sizeChoice = DrinkSizeChoice.resolve(
            id: record.drinkSizeID,
            systemCatalog: catalogs,
            customDrinkSizes: customDrinkSizes
        )

        let placeTitle = record.place.displayTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return RecordDetailPresentation(
            drinkName: drinkChoice?.displayName
                ?? String(localized: "charts.records.row.unknownDrink", locale: locale),
            sizeName: sizeChoice?.displayName,
            priceText: record.price.formattedPrice(locale: locale),
            dateText: dateFormatter(locale: locale, timeZone: timeZone)
                .string(from: record.date),
            rating: record.rating,
            notes: record.notes,
            placeTitle: placeTitle,
            addressText: record.place.address
                .trimmingCharacters(in: .whitespacesAndNewlines),
            coordinates: record.place.coordinates,
            photoURLs: record.photoURLs.compactMap(remoteURL(from:)),
            editedAtText: editedAtText(
                record: record,
                locale: locale,
                timeZone: timeZone
            )
        )
    }

    /// A record photo is always a Storage download URL, so anything
    /// that isn't an absolute http(s) address with a host is junk we
    /// refuse to hand to `AsyncImage`.
    ///
    /// Testing `URL(string:)` for `nil` is not enough: since iOS 17
    /// Foundation's parser happily accepts strings a loader can never
    /// resolve (a bare phrase becomes a relative URL with no scheme),
    /// which would show up as a photo slot stuck on its spinner.
    private static func remoteURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http",
            let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }

    private static func editedAtText(
        record: Record,
        locale: Locale,
        timeZone: TimeZone
    ) -> String? {
        let delta = record.updatedAt.timeIntervalSince(record.createdAt)
        guard delta > editedToleranceSeconds else { return nil }
        return editedFormatter(locale: locale, timeZone: timeZone)
            .string(from: record.updatedAt)
    }

    private static func dateFormatter(locale: Locale, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return formatter
    }

    /// Shorter than the consumption date on purpose — the footnote is
    /// metadata, and a second full-length date competing with the one
    /// in the header would read as two equally important facts.
    private static func editedFormatter(locale: Locale, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }
}
