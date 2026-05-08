import Foundation

/// Axis along which `ChartsStats.compute(...)` groups records before
/// returning the donut/bar/list items.
///
/// The three options mirror the legacy `coffee.md` spec: drink type,
/// country, city. Their interaction (which ones are available given
/// the current filters, which one to advance to after a tap) is
/// codified in `ChartsFilterEngine` — keep the rules there, not on
/// the enum, so they stay testable as a single namespace.
///
/// Order is intentional and visible to the user: the segmented
/// switcher under the chart renders cases in declaration order, and
/// `ChartsFilterEngine.nextGroupBy(after:)` walks them in the same
/// order. Re-arranging cases here re-arranges the UI.
public enum ChartsGroupBy: String, CaseIterable, Hashable, Sendable, Codable {
    /// Group records by `record.drinkTypeID`. Both system drink types
    /// (e.g. `"americano"`) and user-custom UUIDs land in the same
    /// bucketing pass — labelling them is the resolver's job.
    case drinkType
    /// Group records by `record.place.countryCode`. Records whose
    /// place has no country (geocode failure, manual address) form a
    /// non-tappable "Unknown" group instead of a separate `"?"`
    /// bucket — see `ChartsGroupItem.filterValue`.
    case country
    /// Group records by `record.place.cityName`. Same Unknown-group
    /// handling as `country`. Available only when there's exactly
    /// one country filter active (and no city filter) — narrowing to
    /// city without first narrowing to country produces a list with
    /// duplicate city names across countries.
    case city
}

public extension ChartsGroupBy {
    /// SF Symbol name suitable for a low-opacity decorative glyph
    /// rendered inside the donut hole (and reusable wherever else
    /// we need a one-glyph hint at the active grouping axis).
    ///
    /// Matched to the GroupBy counter on the right-hand side of the
    /// list header (`charts.groupBy.counter.*`), so the donut centre
    /// and the counter together speak the same dimension at a
    /// glance:
    ///
    /// - `cup.and.saucer` for drink type — same glyph the AddRecord
    ///   form uses for its hero, the metaphor users already see;
    /// - `globe` for country — neutral and locale-agnostic, avoids
    ///   `globe.europe.africa` which reads odd for users with
    ///   records concentrated outside that region;
    /// - `building.2` for city — silhouette of skyscrapers, more
    ///   recognisable than `building` (single office) or
    ///   `mappin.and.ellipse` (which carries a "this is in Maps"
    ///   association we don't want here).
    var decorativeIconName: String {
        switch self {
        case .drinkType: return "cup.and.saucer"
        case .country:   return "globe"
        case .city:      return "building.2"
        }
    }
}
