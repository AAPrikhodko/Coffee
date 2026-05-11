import Foundation

/// Per-country roll-up for the Countries mode heatmap (C61) and the
/// country-tap sheet (C62). Computed once per records-stream tick by
/// `GeoMapTabViewModel` (C58) into a `[ISO: GeoMapCountryAggregate]`
/// dictionary; the polygon renderer reads it by ISO code without
/// re-iterating records every body re-evaluation.
///
/// Why pure-core (and not just a `[ISO: Int]` cup-counts dict)
/// -----------------------------------------------------------
///
/// The country-tap sheet (C62) needs more than a count — it shows
/// records grouped by city with their own per-city counters, and
/// "first sip in country" / "last sip in country" timestamps for the
/// future GeoStats sheet (C64). Carrying everything in this struct
/// keeps the view-model derived state flat and means tests can pin a
/// single function — `GeoMapCountryAggregate.compute(...)` — instead
/// of three separate aggregators.
public struct GeoMapCountryAggregate: Equatable, Sendable {

    /// ISO 3166-1 alpha-2, uppercased. The dictionary key in the
    /// view-model is the same value — duplicating it inside the
    /// struct keeps callers that drop the dictionary key (e.g. flat
    /// list) self-describing.
    public let countryCode: String

    /// Total qualifying records logged in this country. Drives the
    /// heatmap-intensity bucket via `heatmapBucket`.
    public let cupsCount: Int

    /// Per-city breakdown for the country-tap sheet. Sorted
    /// descending by `cupsCount`, then ascending by `cityName` for
    /// deterministic ties. Records missing `cityName` are folded
    /// into a single `cityName: nil` entry rendered as
    /// "Unknown city" in the sheet.
    public let cities: [CityBreakdown]

    /// Earliest `record.date` in this country. Surfaces in C64
    /// GeoStats as "First sip in {Country}: May 8, 2025".
    public let firstSip: Date

    /// Latest `record.date` in this country. Surfaces alongside
    /// `firstSip` for the "X to Y" range pill.
    public let lastSip: Date

    public struct CityBreakdown: Equatable, Sendable {
        public let cityName: String?
        public let cupsCount: Int

        public init(cityName: String?, cupsCount: Int) {
            self.cityName = cityName
            self.cupsCount = cupsCount
        }
    }

    public init(
        countryCode: String,
        cupsCount: Int,
        cities: [CityBreakdown],
        firstSip: Date,
        lastSip: Date
    ) {
        self.countryCode = countryCode
        self.cupsCount = cupsCount
        self.cities = cities
        self.firstSip = firstSip
        self.lastSip = lastSip
    }

    // MARK: - Heatmap bucket (D35)

    /// Three-bucket heatmap (1-9 / 10-49 / 50+). The renderer maps
    /// these to `brandPrimary.opacity(.35 / .65 / .95)`. Boundaries
    /// were picked from the legacy distribution analysis: most active
    /// users have ≤ 9 cups in their second-most-visited country, so
    /// the lowest bucket reads as "I've been there"; the middle
    /// bucket as "I've spent time"; the top one as "this is my
    /// home country / favourite destination".
    public enum HeatmapBucket: Int, Comparable, Sendable {
        case low = 0     // 1..9
        case medium = 1  // 10..49
        case high = 2    // 50+

        public static func < (lhs: HeatmapBucket, rhs: HeatmapBucket) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Bucket derived from `cupsCount`. Pure function so the renderer
    /// (and the heatmap-legend in C64) can derive consistent colours
    /// without the view-model hand-rolling switches.
    ///
    /// `nil` for `cupsCount == 0`, which currently shouldn't happen
    /// (we don't build aggregates for countries with no records),
    /// but the guard keeps the function total.
    public var heatmapBucket: HeatmapBucket? {
        switch cupsCount {
        case ...0:    return nil
        case 1...9:   return .low
        case 10...49: return .medium
        default:      return .high
        }
    }
}

// MARK: - compute(...)

extension GeoMapCountryAggregate {

    /// Builds the per-country lookup. Records without a non-empty
    /// `place.countryCode` are skipped — the polygon renderer needs
    /// an ISO key to attach intensity to, and the country-tap sheet
    /// needs an ISO key to look an aggregate back up.
    ///
    /// Future-dated records are defensively filtered out (same
    /// reasoning as `GeoMapStats.compute`).
    ///
    /// **Cost:** O(N) over `records` for the country bucket pass +
    /// O(N) inner pass for the per-country city sort, which in
    /// practice runs over a much smaller slice (cups-in-country).
    public static func compute(
        records: [Record],
        now: Date
    ) -> [String: GeoMapCountryAggregate] {

        // Bucket records by uppercased ISO code. Records with a
        // missing / blank countryCode are dropped on the spot.
        var byISO: [String: [Record]] = [:]
        for record in records where record.date <= now {
            guard let iso = normalizedCountryCode(record.place.countryCode) else {
                continue
            }
            byISO[iso, default: []].append(record)
        }

        var result: [String: GeoMapCountryAggregate] = [:]
        result.reserveCapacity(byISO.count)

        for (iso, records) in byISO {
            // Per-city counts. `nil` city collapses to a single
            // dictionary slot (the literal `nil` Optional<String>).
            var cityCounts: [String?: Int] = [:]
            for record in records {
                let normalized = normalizedString(record.place.cityName)
                cityCounts[normalized, default: 0] += 1
            }

            // Sort by cups desc, then city name asc. Putting a `nil`
            // city last is a soft choice — users expect named cities
            // first; the "Unknown city" bucket lives at the bottom
            // of the sheet.
            let sortedCities: [CityBreakdown] = cityCounts
                .map { CityBreakdown(cityName: $0.key, cupsCount: $0.value) }
                .sorted { lhs, rhs in
                    if lhs.cupsCount != rhs.cupsCount {
                        return lhs.cupsCount > rhs.cupsCount
                    }
                    switch (lhs.cityName, rhs.cityName) {
                    case (nil, nil): return false
                    case (nil, _):   return false
                    case (_, nil):   return true
                    case (let l?, let r?): return l < r
                    }
                }

            // First / last sip — single pass over the records of
            // this country. Force-unwraps are safe because every
            // bucket entered the dict via at least one record.
            let firstSip = records.lazy.map(\.date).min()!
            let lastSip = records.lazy.map(\.date).max()!

            result[iso] = GeoMapCountryAggregate(
                countryCode: iso,
                cupsCount: records.count,
                cities: sortedCities,
                firstSip: firstSip,
                lastSip: lastSip
            )
        }

        return result
    }

    // MARK: - String normalisation (mirrors GeoMapStats)

    private static func normalizedString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedCountryCode(_ raw: String?) -> String? {
        normalizedString(raw)?.uppercased()
    }
}
