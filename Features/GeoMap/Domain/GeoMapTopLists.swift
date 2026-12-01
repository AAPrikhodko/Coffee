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

        /// `CityIndex` id (C132). Stable across the stored spellings.
        public let cityID: String

        /// Most used stored spelling; swapped for the device-language
        /// name by `renamingCities(_:)`.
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

        public var id: String { cityID }

        public init(cityID: String, cityName: String, countryCode: String?, cups: Int) {
            self.cityID = cityID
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
        limit: Int = defaultLimit,
        cityIndex: CityIndex? = nil
    ) -> GeoMapTopLists {

        // Defensive future-date filter (mirrors GeoMapStats /
        // GeoMapCountryAggregate).
        let valid = records.lazy.filter { $0.date <= now }

        // Country buckets keyed by uppercased ISO.
        var countryCounts: [String: Int] = [:]
        var countryLastVisit: [String: Date] = [:]

        for record in valid {
            if let country = normalizedCountryCode(record.place.countryCode) {
                countryCounts[country, default: 0] += 1
                countryLastVisit[country] = max(countryLastVisit[country] ?? .distantPast, record.date)
            }
        }

        // Cities come merged from `CityIndex` (C132): spellings of one
        // city share a row, London UK and London ON stay apart.
        let index = cityIndex ?? CityIndex.build(records: records, now: now)
        let sortedCities = index.cities
            .sorted { lhs, rhs in
                if lhs.cupsCount != rhs.cupsCount { return lhs.cupsCount > rhs.cupsCount }
                if lhs.lastVisit != rhs.lastVisit { return lhs.lastVisit > rhs.lastVisit }
                if lhs.name != rhs.name { return lhs.name < rhs.name }
                // Same name in two countries — no-country entries last.
                switch (lhs.countryCode.isEmpty, rhs.countryCode.isEmpty) {
                case (true, false): return false
                case (false, true): return true
                default:            return lhs.countryCode < rhs.countryCode
                }
            }
            .map {
                TopCityEntry(
                    cityID: $0.id,
                    cityName: $0.name,
                    countryCode: $0.countryCode.isEmpty ? nil : $0.countryCode,
                    cups: $0.cupsCount
                )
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

    /// Same lists with city names swapped in by id. Ranking is kept:
    /// a translated name must not reshuffle the podium.
    public func renamingCities(_ names: [String: String]) -> GeoMapTopLists {
        guard !names.isEmpty else { return self }
        return GeoMapTopLists(
            topCities: topCities.map { entry in
                guard let name = names[entry.cityID], !name.isEmpty else { return entry }
                return TopCityEntry(
                    cityID: entry.cityID,
                    cityName: name,
                    countryCode: entry.countryCode,
                    cups: entry.cups
                )
            },
            topCountries: topCountries
        )
    }
}
