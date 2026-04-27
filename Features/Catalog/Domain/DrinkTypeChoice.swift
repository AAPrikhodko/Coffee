import Foundation

/// Either a system catalog drink type (espresso, latte, …) or a
/// user-created custom one (matcha latte 🍵, …).
///
/// Pickers and recent-record rows alike consume this single sum
/// type so they don't need to special-case each path. The numeric
/// id stored on a `Record` is just a `String` — `stableID` is the
/// inverse: it produces the value to write back when the user
/// selects this choice.
public enum DrinkTypeChoice: Equatable, Hashable, Identifiable, Sendable {
    case system(CatalogDrinkType)
    case custom(UserDrinkType)

    /// SwiftUI `Identifiable` id. Prefixed with the case name so
    /// system ids and custom UUIDs can never alias even though
    /// neither universe currently overlaps the other.
    public var id: String {
        switch self {
        case .system(let type): return "system:\(type.id)"
        case .custom(let type): return "custom:\(type.id.uuidString)"
        }
    }

    /// Value written into `Record.drinkTypeID`. System types use
    /// the camelCase catalog id; custom types use the UUID string.
    /// Resolution back to a choice is by `Resolver.resolve(id:)`.
    public var stableID: String {
        switch self {
        case .system(let type): return type.id
        case .custom(let type): return type.id.uuidString
        }
    }

    /// Human-readable name for picker rows and record cells.
    public var displayName: String {
        switch self {
        case .system(let type): return type.displayName
        case .custom(let type): return type.name
        }
    }

    public var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }
}

// MARK: - Resolver

extension DrinkTypeChoice {

    /// Resolves a `Record.drinkTypeID` to a `DrinkTypeChoice`.
    ///
    /// System catalog wins by name (its ids are camelCase strings
    /// guaranteed not to be UUIDs); falls back to user-created
    /// drinks. Returns `nil` when neither catalog knows the id —
    /// which happens for orphan records (e.g. user deletes a
    /// custom type that older records still reference). UI uses
    /// `nil` to render a neutral "—" / fallback avatar so old data
    /// never becomes unreadable.
    public static func resolve(
        id: String,
        systemCatalog: AppCatalogs,
        customDrinkTypes: [UserDrinkType]
    ) -> DrinkTypeChoice? {
        if let system = systemCatalog.drinkType(id: id) {
            return .system(system)
        }
        if let custom = customDrinkTypes.first(where: { $0.id.uuidString == id }) {
            return .custom(custom)
        }
        return nil
    }
}
