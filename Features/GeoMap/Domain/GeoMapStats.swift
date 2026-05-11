import Foundation

/// Rolled-up counters for the GeoMap StatsOverlay (C63) and the full
/// GeoStats sheet (C64). Computed once per records-stream tick by
/// `GeoMapTabViewModel` (C58) and read by the overlay/sheet.
///
/// Why pure-core
/// -------------
///
/// Stats counting is full of cheap-to-misuse edge cases — empty
/// `cityName` strings, missing `countryCode`, future-dated records
/// that slipped past the live stream, ties when picking the favourite
/// city. Doing the math in a pure aggregator lets the C57 test suite
/// pin every boundary without booting MapKit.
///
/// What we deliberately don't compute here
/// ---------------------------------------
///
/// - **Total spent** (`Money`). Aggregating across currencies needs an
///   `FXSnapshot`, which the StatsOverlay doesn't show. The full
///   GeoStats sheet (C64) computes this separately via the same
///   `FXService` path Charts uses; we don't pre-compute it here so a
///   missing FX snapshot never blocks the overlay from rendering.
/// - **Heatmap intensity per country.** That lives in
///   `GeoMapCountryAggregate` because it's a per-polygon concern, not
///   a global counter.
public struct GeoMapStats: Equatable, Sendable {

    /// Total qualifying coffee records the user has logged. Equals
    /// `records.count` after the defensive future-date filter.
    public let totalCups: Int

    /// Distinct, non-empty `place.cityName` values. Whitespace-only
    /// city strings are treated as missing (consistent with how
    /// `Place` accepts them via `decodeIfPresent` but downstream
    /// rendering ignores blanks).
    public let uniqueCities: Int

    /// Distinct, non-empty `place.countryCode` (ISO alpha-2) values.
    /// `Place.init` already uppercases on write — we don't re-touch
    /// the case here.
    public let uniqueCountries: Int

    /// City the user has logged the **most** records in, paired with
    /// its cup count. `nil` when there are no records with a
    /// `cityName`. Tie-break is alphabetic ascending so the same input
    /// always produces the same favourite (deterministic for SwiftUI
    /// re-renders).
    public let favoriteCity: FavoriteCity?

    public struct FavoriteCity: Equatable, Sendable {
        public let cityName: String
        public let cupsCount: Int

        public init(cityName: String, cupsCount: Int) {
            self.cityName = cityName
            self.cupsCount = cupsCount
        }
    }

    public init(
        totalCups: Int,
        uniqueCities: Int,
        uniqueCountries: Int,
        favoriteCity: FavoriteCity?
    ) {
        self.totalCups = totalCups
        self.uniqueCities = uniqueCities
        self.uniqueCountries = uniqueCountries
        self.favoriteCity = favoriteCity
    }

    /// Empty-state seed used by the view-model before its first
    /// records tick lands and by the C36 empty-state UI.
    public static let empty: GeoMapStats = GeoMapStats(
        totalCups: 0,
        uniqueCities: 0,
        uniqueCountries: 0,
        favoriteCity: nil
    )
}

// MARK: - compute(...)

extension GeoMapStats {

    /// Pure aggregator for the four overlay numbers.
    ///
    /// - Parameter records: All records the live stream has surfaced
    ///   for the user. Future-dated records are defensively dropped
    ///   here even though the live stream shouldn't surface them
    ///   (legacy / dev-account data may).
    /// - Parameter now: Reference instant. Records with
    ///   `record.date > now` are ignored; pinning this lets tests
    ///   reproduce the boundary deterministically.
    ///
    /// **Cost:** O(N) over `records` for the three counters + O(C)
    /// over the city dictionary for the favourite-city pick, where C
    /// ≤ N. Cheap enough to call on every records-stream tick.
    public static func compute(
        records: [Record],
        now: Date
    ) -> GeoMapStats {

        // Defensive filter — see type doc above.
        let valid = records.lazy.filter { $0.date <= now }

        // Counters. We use Sets for the distinct-counts so duplicates
        // collapse without a sort pass.
        var cityCupCounts: [String: Int] = [:]
        var distinctCountries = Set<String>()
        var totalCups = 0

        for record in valid {
            totalCups += 1

            if let city = normalizedString(record.place.cityName) {
                cityCupCounts[city, default: 0] += 1
            }

            if let country = normalizedString(record.place.countryCode) {
                distinctCountries.insert(country.uppercased())
            }
        }

        // Favourite city: max by cups, tie-break alphabetic ascending
        // for deterministic rendering across SwiftUI body re-runs.
        let favorite: FavoriteCity? = cityCupCounts
            .max { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                return lhs.key > rhs.key   // reverse so asc wins ties
            }
            .map { FavoriteCity(cityName: $0.key, cupsCount: $0.value) }

        return GeoMapStats(
            totalCups: totalCups,
            uniqueCities: cityCupCounts.count,
            uniqueCountries: distinctCountries.count,
            favoriteCity: favorite
        )
    }

    /// Trims whitespace and treats empty strings as `nil`. Mirrors
    /// what every other aggregator in the project does for optional
    /// place fields — keeps the input contract consistent.
    private static func normalizedString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
