import Foundation

/// Either a system catalog place type (cafe, restaurant, …) or a
/// user-created custom one (my office 🏢, beach kiosk 🏖️, …).
///
/// Pickers and recent-record rows alike consume this single sum
/// type so they don't need to special-case each path. The id stored
/// on a `Record`/`Location.Place` is just a `String` — `stableID`
/// is the inverse: it produces the value to write back when the
/// user selects this choice.
///
/// Visual mapping
/// --------------
///
/// We deliberately render system entries with their SF Symbol
/// (Apple-look, sharp at any size) and custom entries with the
/// user's emoji. That asymmetry is intentional: forcing the user
/// to pick an SF Symbol from a 4000-icon library would tank UX,
/// and emoji is what the drink-types flow already conditioned
/// users to expect.
public enum PlaceTypeChoice: Equatable, Hashable, Identifiable, Sendable {
    case system(CatalogPlaceType)
    case custom(UserPlaceType)

    /// SwiftUI `Identifiable` id. Prefixed with the case name so
    /// system camelCase ids and custom UUIDs can never alias.
    public var id: String {
        switch self {
        case .system(let type): return "system:\(type.id)"
        case .custom(let type): return "custom:\(type.id.uuidString)"
        }
    }

    /// Value written into `Record`/`Location.Place.placeTypeID`.
    /// System types use the camelCase catalog id; custom types
    /// use the UUID string.
    public var stableID: String {
        switch self {
        case .system(let type): return type.id
        case .custom(let type): return type.id.uuidString
        }
    }

    /// Human-readable name for picker rows.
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

extension PlaceTypeChoice {

    /// Resolves a `placeTypeID` string to a `PlaceTypeChoice`.
    ///
    /// System catalog wins by name (its ids are camelCase strings
    /// guaranteed not to be UUIDs); falls back to user-created
    /// place types. Returns `nil` when neither catalog knows the
    /// id — the orphan case after a user deletes a custom place
    /// type that older records still reference. UI uses `nil` to
    /// render a neutral "—" / generic pin so old data never
    /// becomes unreadable.
    public static func resolve(
        id: String,
        systemCatalog: AppCatalogs,
        customPlaceTypes: [UserPlaceType]
    ) -> PlaceTypeChoice? {
        if let system = systemCatalog.placeType(id: id) {
            return .system(system)
        }
        if let custom = customPlaceTypes.first(where: { $0.id.uuidString == id }) {
            return .custom(custom)
        }
        return nil
    }
}
