import Foundation

/// One city on the "My country" map: a merged group of records that
/// the user would call the same place.
public struct GeoMapCity: Identifiable, Equatable, Sendable {
    /// Stable across ticks while the city keeps its name: country, the
    /// normalised display name and an ordinal that separates namesakes.
    public let id: String
    public let name: String
    public let countryCode: String
    /// Mean of the member records' coordinates.
    public let coordinates: Location.Coordinates
    public let cupsCount: Int
    /// Newest first.
    public let recordIDs: [UUID]
    public let firstVisit: Date
    public let lastVisit: Date
}

/// Cities of one country plus the counters for the overlay pill.
public struct GeoMapCitySummary: Equatable, Sendable {
    public let countryCode: String
    /// Most cups first, ties by name.
    public let cities: [GeoMapCity]
    /// Every qualifying record in the country, including unassigned ones.
    public let cupsCount: Int
    /// Records without a city name and no city within `mergeRadiusMeters`.
    public let unassignedCount: Int

    public static func empty(countryCode: String) -> GeoMapCitySummary {
        GeoMapCitySummary(countryCode: countryCode, cities: [], cupsCount: 0, unassignedCount: 0)
    }
}

/// Pure "records → cities of a country" aggregation.
///
/// `cityName` comes from the device-language geocoder at save time, so
/// the same city can arrive as "Москва" and "Moscow", as a district
/// ("Vake" inside Tbilisi), or not at all. Name equality alone splits
/// those and merges far-apart namesakes, so grouping goes:
///
/// 1. Group by normalised name (case, diacritics, "ё" folded).
/// 2. Inside a name, split points farther than `sameNameRadiusMeters`
///    apart (namesakes in different regions).
/// 3. Union groups whose centres are within `mergeRadiusMeters`
///    (language variants, districts). The most used spelling wins.
/// 4. Records without a name join the nearest city within
///    `mergeRadiusMeters`, otherwise count as unassigned.
///
/// Known limits: neighbouring towns closer than the merge radius
/// collapse into one; centroids are plain lat/lon means, fine inside a
/// country but not across the antimeridian (Chukotka).
public enum GeoMapCityAggregate {

    public static let sameNameRadiusMeters: Double = 50_000
    public static let mergeRadiusMeters: Double = 15_000

    public static func compute(
        records: [Record],
        countryCode: String,
        now: Date
    ) -> GeoMapCitySummary {
        let country = countryCode.uppercased()
        let inCountry = records.filter { $0.date <= now && $0.place.countryCode == country }
        guard !inCountry.isEmpty else { return .empty(countryCode: country) }
        let grouped = cities(of: inCountry, countryCode: country)
        return GeoMapCitySummary(
            countryCode: country,
            cities: grouped.cities,
            cupsCount: inCountry.count,
            unassignedCount: grouped.unassignedCount
        )
    }

    /// Steps 1–4 over records already narrowed to one country. Shared
    /// with `CityIndex`, which runs it per country for every surface.
    static func cities(
        of countryRecords: [Record],
        countryCode: String
    ) -> (cities: [GeoMapCity], unassignedCount: Int) {
        let inCountry = countryRecords
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }

        var named: [String: [Record]] = [:]
        var unnamed: [Record] = []
        for record in inCountry {
            if let key = normalizedName(record.place.cityName) {
                named[key, default: []].append(record)
            } else {
                unnamed.append(record)
            }
        }

        var groups: [Group] = []
        for key in named.keys.sorted() {
            groups += splitByDistance(named[key] ?? [])
        }
        var merged = mergeNearby(groups)

        var unassigned = 0
        for record in unnamed {
            let nearest = merged.indices
                .map { ($0, merged[$0].centroid.distance(to: record.place.coordinates)) }
                .filter { $0.1 <= mergeRadiusMeters }
                .min { $0.1 < $1.1 }
            if let (index, _) = nearest {
                merged[index].records.append(record)
            } else {
                unassigned += 1
            }
        }

        return (makeCities(merged, countryCode: countryCode), unassigned)
    }

    /// Trim, fold case and diacritics ("Ё" → "е", "São" → "sao").
    static func normalizedName(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: - Steps

    private struct Group {
        var records: [Record]

        var centroid: Location.Coordinates {
            let n = Double(records.count)
            let lat = records.reduce(0) { $0 + $1.place.coordinates.latitude } / n
            let lon = records.reduce(0) { $0 + $1.place.coordinates.longitude } / n
            return Location.Coordinates(latitude: lat, longitude: lon)
        }
    }

    private static func splitByDistance(_ records: [Record]) -> [Group] {
        var groups: [Group] = []
        for record in records {
            if let index = groups.firstIndex(where: {
                $0.centroid.distance(to: record.place.coordinates) <= sameNameRadiusMeters
            }) {
                groups[index].records.append(record)
            } else {
                groups.append(Group(records: [record]))
            }
        }
        return groups
    }

    private static func mergeNearby(_ groups: [Group]) -> [Group] {
        var parent = Array(groups.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { i = parent[i] }
            return i
        }
        let centroids = groups.map(\.centroid)
        for i in groups.indices {
            for j in groups.indices where j > i {
                if centroids[i].distance(to: centroids[j]) <= mergeRadiusMeters {
                    parent[root(j)] = root(i)
                }
            }
        }
        var byRoot: [Int: Group] = [:]
        var order: [Int] = []
        for i in groups.indices {
            let r = root(i)
            if byRoot[r] == nil {
                byRoot[r] = Group(records: [])
                order.append(r)
            }
            byRoot[r]?.records += groups[i].records
        }
        return order.compactMap { byRoot[$0] }
    }

    private static func makeCities(_ groups: [Group], countryCode: String) -> [GeoMapCity] {
        let drafts = groups.map { group -> (name: String, key: String, group: Group) in
            let name = displayName(group.records)
            return (name, normalizedName(name) ?? name, group)
        }
        var ordinals: [String: Int] = [:]
        let firstVisitOrder = drafts.sorted {
            let lhs = $0.group.records.map(\.date).min() ?? .distantPast
            let rhs = $1.group.records.map(\.date).min() ?? .distantPast
            return (lhs, $0.key) < (rhs, $1.key)
        }
        var ids: [String] = []
        for draft in firstVisitOrder {
            let ordinal = ordinals[draft.key, default: 0]
            ordinals[draft.key] = ordinal + 1
            ids.append(ordinal == 0 ? "\(countryCode):\(draft.key)" : "\(countryCode):\(draft.key):\(ordinal)")
        }

        return zip(firstVisitOrder, ids)
            .map { draft, id in
                let dates = draft.group.records.map(\.date)
                let newestFirst = draft.group.records.sorted {
                    ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString)
                }
                return GeoMapCity(
                    id: id,
                    name: draft.name,
                    countryCode: countryCode,
                    coordinates: draft.group.centroid,
                    cupsCount: draft.group.records.count,
                    recordIDs: newestFirst.map(\.id),
                    firstVisit: dates.min() ?? .distantPast,
                    lastVisit: dates.max() ?? .distantPast
                )
            }
            .sorted {
                if $0.cupsCount != $1.cupsCount { return $0.cupsCount > $1.cupsCount }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    /// Most frequent trimmed spelling; ties alphabetical.
    private static func displayName(_ records: [Record]) -> String {
        var counts: [String: Int] = [:]
        for record in records {
            guard let name = record.place.cityName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { continue }
            counts[name, default: 0] += 1
        }
        return counts.max {
            if $0.value != $1.value { return $0.value < $1.value }
            return $0.key > $1.key
        }?.key ?? ""
    }
}

extension GeoMapCityAggregate {

    /// Distinct places among `records` for the city sheet header: the
    /// place name folded like city names, the address when there is no
    /// name. Records with neither don't count.
    public static func distinctPlacesCount(in records: [Record]) -> Int {
        Set(records.compactMap { normalizedName($0.place.name) ?? normalizedName($0.place.address) }).count
    }
}

/// Which country the "My country" mode shows.
public enum HomeCountryResolver {

    /// Profile country if set; otherwise the country with the most
    /// records (ties alphabetical); otherwise the device region.
    public static func resolve(
        profileCountryCode: String?,
        records: [Record],
        regionCode: String?
    ) -> String? {
        if let code = validCode(profileCountryCode) { return code }
        var counts: [String: Int] = [:]
        for record in records {
            if let code = validCode(record.place.countryCode) { counts[code, default: 0] += 1 }
        }
        if let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            return top.key
        }
        return validCode(regionCode)
    }

    private static func validCode(_ raw: String?) -> String? {
        guard let code = raw?.trimmingCharacters(in: .whitespaces).uppercased(),
              code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return code
    }
}
