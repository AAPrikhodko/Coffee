import Foundation

/// Either a system catalog drink size (`ml100`, `ml250`, …) or a
/// user-created custom one.
///
/// Pickers and recent-record rows alike consume this single sum
/// type so they don't need to special-case each path. The id stored
/// on a `Record` is just a `String` — `stableID` is the inverse: it
/// produces the value to write back when the user selects this
/// choice.
///
/// Mirrors `DrinkTypeChoice` for symmetry — the only meaningful
/// difference is that drink sizes have no free-form label (their
/// display name is the locale-formatted volume), so `displayName`
/// always reduces to a `MeasurementFormatter` call.
public enum DrinkSizeChoice: Equatable, Hashable, Identifiable, Sendable {
    case system(CatalogDrinkSize)
    case custom(UserDrinkSize)

    /// SwiftUI `Identifiable` id. Prefixed with the case name so
    /// system ids and custom UUIDs can never alias even though
    /// neither universe currently overlaps the other.
    public var id: String {
        switch self {
        case .system(let size): return "system:\(size.id)"
        case .custom(let size): return "custom:\(size.id.uuidString)"
        }
    }

    /// Value written into `Record.drinkSizeID`. System sizes use the
    /// catalog id; custom sizes use the UUID string. Resolution back
    /// to a choice is by `Resolver.resolve(id:)`.
    public var stableID: String {
        switch self {
        case .system(let size): return size.id
        case .custom(let size): return size.id.uuidString
        }
    }

    /// Locale-formatted volume. Both branches go through
    /// `MeasurementFormatter`, so the picker's two sections render
    /// with identical typography and unit symbols.
    public var displayName: String {
        switch self {
        case .system(let size): return size.displayName
        case .custom(let size): return size.displayName
        }
    }

    /// Volume in millilitres — exposed so dedup logic in the
    /// ViewModel can compare sizes by volume across system/custom
    /// without unwrapping the case.
    public var volumeML: Int {
        switch self {
        case .system(let size): return size.volumeML
        case .custom(let size): return size.volumeML
        }
    }

    public var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }
}

// MARK: - Resolver

extension DrinkSizeChoice {

    /// Resolves a `Record.drinkSizeID` to a `DrinkSizeChoice`.
    ///
    /// System catalog wins by name (its ids are camelCase strings
    /// guaranteed not to be UUIDs); falls back to user-created
    /// sizes. Returns `nil` when neither catalog knows the id —
    /// orphan after a custom-size delete. UI uses `nil` to render a
    /// neutral "—" so old data never becomes unreadable.
    public static func resolve(
        id: String,
        systemCatalog: AppCatalogs,
        customDrinkSizes: [UserDrinkSize]
    ) -> DrinkSizeChoice? {
        if let system = systemCatalog.drinkSize(id: id) {
            return .system(system)
        }
        if let custom = customDrinkSizes.first(where: { $0.id.uuidString == id }) {
            return .custom(custom)
        }
        return nil
    }
}
