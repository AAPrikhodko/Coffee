import Foundation

/// Aggregated, validated catalogs ready for consumption by features.
///
/// `CatalogService.load()` returns this struct. Once loaded it is
/// immutable for the lifetime of the app — bundled JSON sources are
/// known to be valid at build time.
public struct AppCatalogs: Equatable, Sendable {
    public let drinkTypes: [CatalogDrinkType]
    public let drinkSizes: [CatalogDrinkSize]
    public let placeTypes: [CatalogPlaceType]

    /// Internal lookup tables built once at construction time so id
    /// resolution stays O(1) regardless of catalog size.
    private let drinkTypesByID: [String: CatalogDrinkType]
    private let drinkSizesByID: [String: CatalogDrinkSize]
    private let placeTypesByID: [String: CatalogPlaceType]

    public init(
        drinkTypes: [CatalogDrinkType],
        drinkSizes: [CatalogDrinkSize],
        placeTypes: [CatalogPlaceType]
    ) {
        self.drinkTypes = drinkTypes
        self.drinkSizes = drinkSizes
        self.placeTypes = placeTypes

        var dtIndex: [String: CatalogDrinkType] = [:]
        dtIndex.reserveCapacity(drinkTypes.count)
        for type in drinkTypes { dtIndex[type.id] = type }
        self.drinkTypesByID = dtIndex

        var dsIndex: [String: CatalogDrinkSize] = [:]
        dsIndex.reserveCapacity(drinkSizes.count)
        for size in drinkSizes { dsIndex[size.id] = size }
        self.drinkSizesByID = dsIndex

        var ptIndex: [String: CatalogPlaceType] = [:]
        ptIndex.reserveCapacity(placeTypes.count)
        for type in placeTypes { ptIndex[type.id] = type }
        self.placeTypesByID = ptIndex
    }

    public static func == (lhs: AppCatalogs, rhs: AppCatalogs) -> Bool {
        lhs.drinkTypes == rhs.drinkTypes
            && lhs.drinkSizes == rhs.drinkSizes
            && lhs.placeTypes == rhs.placeTypes
    }
}

// MARK: - Lookups

extension AppCatalogs {
    public func drinkType(id: String) -> CatalogDrinkType? {
        drinkTypesByID[id]
    }

    public func drinkSize(id: String) -> CatalogDrinkSize? {
        drinkSizesByID[id]
    }

    public func placeType(id: String) -> CatalogPlaceType? {
        placeTypesByID[id]
    }
}

// MARK: - Validation

extension AppCatalogs {
    /// Errors detected during structural validation of catalogs loaded
    /// from a source. `BundledCatalogService.load()` runs validation and
    /// throws these — the app never starts with malformed catalogs.
    public enum ValidationError: Error, Equatable {
        case emptyCatalog(name: String)
        case duplicateID(catalog: String, id: String)
        case invalidID(catalog: String, id: String)
    }

    /// Checks invariants that must hold for the app to behave correctly:
    /// every catalog has at least one entry, ids are unique within a
    /// catalog, ids match the lowercase-camelCase convention.
    public func validate() throws {
        try Self.validate(name: "drinkTypes", ids: drinkTypes.map(\.id))
        try Self.validate(name: "drinkSizes", ids: drinkSizes.map(\.id))
        try Self.validate(name: "placeTypes", ids: placeTypes.map(\.id))
    }

    private static func validate(name: String, ids: [String]) throws {
        guard !ids.isEmpty else { throw ValidationError.emptyCatalog(name: name) }
        var seen: Set<String> = []
        for id in ids {
            guard isValidID(id) else { throw ValidationError.invalidID(catalog: name, id: id) }
            guard !seen.contains(id) else { throw ValidationError.duplicateID(catalog: name, id: id) }
            seen.insert(id)
        }
    }

    /// Catalog ids must be non-empty, ASCII alphanumeric, start with a
    /// lowercase letter. We deliberately disallow underscores so the
    /// convention matches Swift property naming and Firestore field
    /// names (Firestore disallows leading underscores anyway).
    private static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty else { return false }
        let scalars = id.unicodeScalars
        guard let first = scalars.first,
              CharacterSet.lowercaseLetters.contains(first) else { return false }
        for scalar in scalars {
            let isLowercase = CharacterSet.lowercaseLetters.contains(scalar)
            let isUppercase = CharacterSet.uppercaseLetters.contains(scalar)
            let isDigit = CharacterSet.decimalDigits.contains(scalar)
            guard isLowercase || isUppercase || isDigit else { return false }
        }
        return true
    }
}
