import Foundation

/// One active narrowing constraint on the Charts records set.
///
/// A filter says "only count records whose `<kind>` equals `<value>`".
/// Up to one filter per kind can be active at a time —
/// `ChartsFilterEngine.applyingFilter(...)` enforces that by replacing
/// existing same-kind filters rather than appending. Multiple kinds
/// stack as logical AND.
///
/// Stable-id values
/// ----------------
///
/// `value` is the **stable key**, never the display label. We
/// deliberately diverge from the legacy chart implementation here
/// because it filtered on `drinkType.displayName` / raw country
/// codes / raw city names — meaning a localised relabel of a drink
/// type would orphan every saved filter, and a custom drink named
/// `"Latte 2"` couldn't be told from a system `"Latte"`. The new
/// encoding:
///
/// - `.drinkType` — `drinkTypeID` (system constant or custom UUID)
/// - `.country` — ISO 3166-1 alpha-2 country code, uppercased
/// - `.city` — `CityIndex` city id (C132; raw `cityName` before, which
///   split "Paris" from "Париж"). `ChartsViewModel` re-pins saved
///   values with `CityIndex.resolveCityFilterValue`.
///
/// UI is responsible for resolving the value back to a localised
/// label at render time (`ChartsResolver` does that for filter chips).
public struct ChartsFilter: Identifiable, Equatable, Hashable, Sendable, Codable {

    /// Which axis the filter narrows.
    public enum Kind: String, Equatable, Hashable, Sendable, Codable {
        case drinkType
        case country
        case city
    }

    public let kind: Kind
    /// Non-empty stable key. Empty / whitespace strings are rejected
    /// at the call-site (the engine guards on this); the type itself
    /// stays permissive on decode for round-trip safety.
    public let value: String

    public init(kind: Kind, value: String) {
        self.kind = kind
        // Normalise country codes to uppercase so "us" and "US" don't
        // produce two distinct filters. Other kinds keep their value
        // as-is — drinkTypeID and city ids are already canonical.
        if kind == .country {
            self.value = value.uppercased()
        } else {
            self.value = value
        }
    }

    /// Composite identity that lets `Identifiable` drive `ForEach`
    /// without conflating "same drink type filter, different value"
    /// with "two unrelated filters".
    public var id: String { "\(kind.rawValue):\(value)" }
}
