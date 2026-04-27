import Foundation

/// One coffee a user logged. The single source of truth for everything
/// the app shows: home stats, charts, calendar, geo map, history list.
///
/// Design notes
/// ------------
///
/// 1. **Foreign keys, not enums.** `drinkTypeID` / `drinkSizeID` are
///    `String` ids into the bundled catalogs (`CatalogDrinkType`,
///    `CatalogDrinkSize`). Catalogs evolve independently of records:
///    renaming "americano" → "americano_classic" must not invalidate
///    records logged with the old id, so the stored id is treated as
///    opaque historical data. `AppCatalogs.drinkType(id:)` resolves
///    them at render time, returning `nil` for unknown ids — the UI
///    falls back gracefully rather than crashing.
///
/// 2. **`Money`, not `(Double, Currency)`.** `price` carries its
///    currency with it, so a record from Tokyo and a record from
///    Berlin remain self-describing in any aggregation. Arithmetic
///    routes through `Money.adding` which refuses cross-currency
///    sums; the FX layer (C24) is responsible for normalising before
///    summing.
///
/// 3. **Embedded `Place`, not a foreign key.** Places are
///    record-bound — every record gets its own coordinates / address
///    snapshot at the moment of creation. We deliberately do *not*
///    deduplicate "the same café visited twice" into a shared
///    document: a coffee shop may close, change name, or move, and
///    historical records must keep showing what the user actually
///    typed. Stats that group "by place" do so by name+coordinates
///    similarity at query time, not by shared identity.
///
/// 4. **Audit timestamps.** `createdAt` is set once, when the record
///    is first persisted; `updatedAt` advances on every server-side
///    write. They power offline conflict resolution (last-write-wins
///    by `updatedAt`) and the "edited" badge in history.
public struct Record: Identifiable, Equatable, Hashable, Sendable, Codable {

    /// Stable identity. Generated client-side so a record is
    /// addressable the instant it's typed, before it round-trips
    /// through Firestore.
    public let id: UUID

    /// Owner of this record. Mirrors the Firestore path
    /// `/users/{userID}/records/{id}` and is denormalised onto the
    /// document so security rules can validate it without a parent
    /// lookup.
    public let userID: String

    /// Foreign key into `CatalogDrinkType` (e.g. `"americano"`).
    public let drinkTypeID: String

    /// Foreign key into `CatalogDrinkSize` (e.g. `"ml250"`).
    public let drinkSizeID: String

    /// Amount paid, in the original currency of purchase.
    public let price: Money

    /// Wall-clock instant the coffee was consumed (not persisted).
    public let date: Date

    /// Where it was consumed.
    public let place: Location.Place

    /// Optional 1–5 star rating. `nil` means "user didn't rate".
    public let rating: Int?

    /// Optional free-text note (max 1000 chars enforced by validation
    /// at the form layer, not here — the type stays permissive on
    /// decode so legacy data round-trips even if limits change).
    public let notes: String?

    /// Server-set when the document is first written, then immutable.
    public let createdAt: Date

    /// Server-set on every write. Drives "last-write-wins" merging.
    public let updatedAt: Date

    public init(
        id: UUID = UUID(),
        userID: String,
        drinkTypeID: String,
        drinkSizeID: String,
        price: Money,
        date: Date,
        place: Location.Place,
        rating: Int? = nil,
        notes: String? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.userID = userID
        self.drinkTypeID = drinkTypeID
        self.drinkSizeID = drinkSizeID
        self.price = price
        self.date = date
        self.place = place
        self.rating = Record.normalizedRating(rating)
        self.notes = Record.normalizedNotes(notes)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id, userID, drinkTypeID, drinkSizeID, price, date, place,
             rating, notes, createdAt, updatedAt
    }

    /// Custom decoder routes through `init(...)` so rating clamping
    /// and notes trimming apply to legacy/untrusted data the same way
    /// they apply to client-side construction.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            userID: try container.decode(String.self, forKey: .userID),
            drinkTypeID: try container.decode(String.self, forKey: .drinkTypeID),
            drinkSizeID: try container.decode(String.self, forKey: .drinkSizeID),
            price: try container.decode(Money.self, forKey: .price),
            date: try container.decode(Date.self, forKey: .date),
            place: try container.decode(Location.Place.self, forKey: .place),
            rating: try container.decodeIfPresent(Int.self, forKey: .rating),
            notes: try container.decodeIfPresent(String.self, forKey: .notes),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt)
        )
    }
}

// MARK: - Normalization

extension Record {
    /// Rating range. Exposed so the form layer can build a 1...5
    /// `Slider`/`Picker` from the same source of truth.
    public static let ratingRange: ClosedRange<Int> = 1...5

    /// Out-of-range ratings collapse to `nil` rather than throwing —
    /// historical data with a stray `0` or `6` shouldn't fail to load.
    static func normalizedRating(_ raw: Int?) -> Int? {
        guard let raw, ratingRange.contains(raw) else { return nil }
        return raw
    }

    /// Whitespace-only notes become `nil` so empty strings don't
    /// leak into the UI as blank trailing rows.
    static func normalizedNotes(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Catalog resolution

extension Record {
    /// Resolves this record's drink type against the supplied catalog,
    /// returning `nil` if the id was deprecated. Centralising the
    /// lookup here keeps call sites tidy and testable.
    public func drinkType(in catalogs: AppCatalogs) -> CatalogDrinkType? {
        catalogs.drinkType(id: drinkTypeID)
    }

    public func drinkSize(in catalogs: AppCatalogs) -> CatalogDrinkSize? {
        catalogs.drinkSize(id: drinkSizeID)
    }

    public func placeType(in catalogs: AppCatalogs) -> CatalogPlaceType? {
        catalogs.placeType(id: place.placeTypeID)
    }
}
