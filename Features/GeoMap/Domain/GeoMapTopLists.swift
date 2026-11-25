import Foundation

/// Top-N city / country roll-ups for the unified GeoStats sheet (C64).
///
/// Design intent
/// -------------
///
/// The GeoStats sheet is **compact, geo-only**: three headline tiles
/// (cups · cities · countries from `GeoMapStats`) plus two leaderboards
/// — top cities and top countries by cup count. Drink-type breakdown,
/// FX-aware spend, narrative insights and rating-based stories live
/// elsewhere (Charts tab and the future Home insights surface).
///
/// Why a separate type from `GeoMapStats`
/// --------------------------------------
///
/// `GeoMapStats` is recomputed on every records-stream tick because
/// the floating overlay pill consumes its three counters live.
/// Top-N requires **sorting** O(C·log C) over distinct cities and
/// countries — cheap in absolute terms (low thousands max) but still
/// wasted work on every typeahead-class repository emission. By
/// keeping top-lists in their own type we can compute them lazily,
/// **once** when the sheet opens, the same way Charts splits
/// `ChartsStats` from `ChartsFilterEngine`.
///
/// Why not derive from `[String: GeoMapCountryAggregate]`
/// ------------------------------------------------------
///
/// The aggregate folds every record without `cityName` into a single
/// `nil` slot per country. That collapses information we want for
/// the `topCities` leaderboard — five "Unknown city" rows from
/// records in five different countries should not surface as a
/// single overweight entry. Computing top-cities directly from
/// `records` lets us drop unnamed entries cleanly while still
/// distinguishing same-name cities in different countries
/// (London UK vs London ON).
public struct GeoMapTopLists: Equatable, Sendable {

    /// Ranked list of cities, longest first. Capped to the
    /// `limit` argument passed into `compute`.
    public let topCities: [TopCityEntry]

    /// Ranked list of countries (ISO uppercased), longest first.
    /// Capped to `limit`.
    public let topCountries: [TopCountryEntry]

    public struct TopCityEntry: Equatable, Sendable, Identifiable {

        /// Verbatim city string from `Record.place.cityName`,
        /// trimmed of leading/trailing whitespace. Never empty
        /// (records with blank city name are dropped during
        /// `compute`).
        public let cityName: String

        /// ISO alpha-2 of the city's country, uppercased. May be
        /// `nil` when the underlying records don't carry a
        /// country code (geocode failures, manual map-pick
        /// without geocode result). Drives the flag emoji
        /// rendered next to the city name in the leaderboard.
        public let countryCode: String?

        /// Cup count contributed by this exact (city, country)
        /// pair.
        public let cups: Int

        /// `Identifiable` conformance for SwiftUI `ForEach`.
        /// Composite of city + country so London UK and London
        /// ON resolve to two distinct rows even though the city
        /// name is shared.
        public var id: String { cityName + "|" + (countryCode ?? "—") }

        public init(cityName: String, countryCode: String?, cups: Int) {
            self.cityName = cityName
            self.countryCode = countryCode
            self.cups = cups
        }
    }

    public struct TopCountryEntry: Equatable, Sendable, Identifiable {

        /// ISO 3166-1 alpha-2, uppercased. Never empty.
        public let iso: String

        /// Cup count for this country.
        public let cups: Int

        public var id: String { iso }

        public init(iso: String, cups: Int) {
            self.iso = iso
            self.cups = cups
        }
    }

    public init(topCities: [TopCityEntry], topCountries: [TopCountryEntry]) {
        self.topCities = topCities
        self.topCountries = topCountries
    }

    /// Empty seed used by SwiftUI previews and the C36 empty-state
    /// rendering before the first records-stream tick lands.
    public static let empty: GeoMapTopLists = GeoMapTopLists(
        topCities: [],
        topCountries: []
    )
}

// MARK: - compute(...)

extension GeoMapTopLists {

    /// Default leaderboard length. Matches D-C64.1 — top-5 fits the
    /// `.medium` detent of the GeoStats sheet without forcing a
    /// `.large` ramp.
    public static let defaultLimit: Int = 5

    /// Builds the two leaderboards from a snapshot of records.
    ///
    /// - Parameters:
    ///   - records: Live snapshot from the repository. Records
    ///     with `record.date > now` are defensively dropped.
    ///   - now: Reference instant for the future-date filter.
    ///     Pinning makes the function deterministic in tests.
    ///   - limit: Maximum entries per list. Pass `0` to disable
    ///     the cap; pass `nil`-equivalent values via the default
    ///     argument.
    ///
    /// - Returns: A populated `GeoMapTopLists`. When there are no
    ///   qualifying records both lists are empty (matches
    ///   `GeoMapTopLists.empty`).
    ///
    /// **Tie-breaking.** Equal cup counts put the most recently
    /// visited place first (C110 — alphabetical ISO order ranked
    /// Madagascar above Russia for no reason the user could see),
    /// then alphabetically — by city name + country code for
    /// cities, by ISO for countries — so the same input always
    /// renders in the same order across SwiftUI body re-runs.
    public static func compute(
        records: [Record],
        now: Date,
        limit: Int = defaultLimit
    ) -> GeoMapTopLists {

        // Defensive future-date filter (mirrors GeoMapStats /
        // GeoMapCountryAggregate).
        let valid = records.lazy.filter { $0.date <= now }

        // City buckets keyed by (cityName, countryCode) so cities
        // with the same name in different countries don't collide.
        var cityCounts: [CityKey: Int] = [:]
        var cityLastVisit: [CityKey: Date] = [:]

        // Country buckets keyed by uppercased ISO.
        var countryCounts: [String: Int] = [:]
        var countryLastVisit: [String: Date] = [:]

        for record in valid {
            if let city = normalizedString(record.place.cityName) {
                let country = normalizedCountryCode(record.place.countryCode)
                let key = CityKey(cityName: city, countryCode: country)
                cityCounts[key, default: 0] += 1
                cityLastVisit[key] = max(cityLastVisit[key] ?? .distantPast, record.date)
            }

            if let country = normalizedCountryCode(record.place.countryCode) {
                countryCounts[country, default: 0] += 1
                countryLastVisit[country] = max(countryLastVisit[country] ?? .distantPast, record.date)
            }
        }

        let sortedCities = cityCounts
            .map { TopCityEntry(cityName: $0.key.cityName,
                                countryCode: $0.key.countryCode,
                                cups: $0.value) }
            .sorted { lhs, rhs in
                if lhs.cups != rhs.cups { return lhs.cups > rhs.cups }
                let lhsLast = cityLastVisit[CityKey(cityName: lhs.cityName, countryCode: lhs.countryCode)] ?? .distantPast
                let rhsLast = cityLastVisit[CityKey(cityName: rhs.cityName, countryCode: rhs.countryCode)] ?? .distantPast
                if lhsLast != rhsLast { return lhsLast > rhsLast }
                if lhs.cityName != rhs.cityName { return lhs.cityName < rhs.cityName }
                // Same city name in two countries with the same
                // count — break by country (nil last so named
                // entries lead).
                switch (lhs.countryCode, rhs.countryCode) {
                case (nil, nil):       return false
                case (nil, _):         return false
                case (_, nil):         return true
                case (let l?, let r?): return l < r
                }
            }

        let sortedCountries = countryCounts
            .map { TopCountryEntry(iso: $0.key, cups: $0.value) }
            .sorted { lhs, rhs in
                if lhs.cups != rhs.cups { return lhs.cups > rhs.cups }
                let lhsLast = countryLastVisit[lhs.iso] ?? .distantPast
                let rhsLast = countryLastVisit[rhs.iso] ?? .distantPast
                if lhsLast != rhsLast { return lhsLast > rhsLast }
                return lhs.iso < rhs.iso
            }

        return GeoMapTopLists(
            topCities: capped(sortedCities, limit: limit),
            topCountries: capped(sortedCountries, limit: limit)
        )
    }

    // MARK: - Helpers

    /// Composite key for `cityCounts` — a `Hashable` pair of
    /// trimmed city name and (optional) uppercased country code.
    /// Defined locally rather than as `(String, String?)` because
    /// Swift dictionaries don't allow tuple keys.
    private struct CityKey: Hashable {
        let cityName: String
        let countryCode: String?
    }

    private static func capped<T>(_ array: [T], limit: Int) -> [T] {
        guard limit > 0, array.count > limit else { return array }
        return Array(array.prefix(limit))
    }

    /// Trims whitespace and treats empty strings as `nil` —
    /// same contract `GeoMapStats` and `GeoMapCountryAggregate`
    /// use for optional place fields.
    private static func normalizedString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedCountryCode(_ raw: String?) -> String? {
        normalizedString(raw)?.uppercased()
    }
}
