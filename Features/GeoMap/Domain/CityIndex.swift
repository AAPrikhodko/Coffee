import Foundation

/// Which city every record belongs to, across all countries.
///
/// `cityName` is stored in the device language of the moment, so the
/// same city arrives as "Paris" and "Париж". Every surface that counts
/// or groups cities (GeoStats, country sheet, Charts, Home) reads this
/// index instead of the raw string.
///
/// 1. **Spelling groups.** Records group by country and normalised
///    stored name; one name farther apart than
///    `GeoMapCityAggregate.sameNameRadiusMeters` splits into namesakes.
///    Each group has a stable `key` ("FR:paris", "US:london:1").
/// 2. **Merge by geocoder.** `localizedNames` (group key → the city the
///    geocoder names for the group's point, in the UI language) merges
///    groups the geocoder calls the same within the same radius:
///    "Paris" and "Париж" both come back as "Париж".
///
/// Distance alone is not a merge rule: suburbs within a few km of a
/// city ("деревня Рассказовка", "деревня Лапшинка" next to Moscow) are
/// separate places unless the geocoder says otherwise. Until a group's
/// name is known it stays apart, so a fresh install may briefly show
/// both spellings. Records without a city name belong to no city.
public struct CityIndex: Equatable, Sendable {

    /// One spelling group: what `CityNameDirectory` geocodes.
    public struct NameGroup: Equatable, Sendable {
        public let key: String
        /// Newest record's point: a real place inside the locality the
        /// stored name came from.
        public let anchor: Location.Coordinates
    }

    /// Most cups first, ties by name.
    public let cities: [GeoMapCity]
    public let nameGroups: [NameGroup]

    private let cityIDByRecordID: [UUID: String]
    private let positionByCityID: [String: Int]
    /// Normalised stored and localised names per city, to re-resolve
    /// persisted filter values.
    private let nameKeysByCityID: [String: Set<String>]

    public static let empty = CityIndex(
        cities: [],
        nameGroups: [],
        cityIDByRecordID: [:],
        positionByCityID: [:],
        nameKeysByCityID: [:]
    )

    public static func build(
        records: [Record],
        now: Date,
        localizedNames: [String: String] = [:]
    ) -> CityIndex {
        var byCountry: [String: [Record]] = [:]
        for record in records where record.date <= now {
            guard GeoMapCityAggregate.normalizedName(record.place.cityName) != nil else { continue }
            byCountry[countryKey(record.place.countryCode), default: []].append(record)
        }

        var cities: [GeoMapCity] = []
        var nameGroups: [NameGroup] = []
        var nameKeysByCityID: [String: Set<String>] = [:]
        for country in byCountry.keys.sorted() {
            let groups = spellingGroups(byCountry[country] ?? [], country: country)
            nameGroups += groups.map { NameGroup(key: $0.key, anchor: $0.newest.place.coordinates) }
            for members in merge(groups, localizedNames: localizedNames) {
                let city = makeCity(members, country: country, localizedNames: localizedNames)
                cities.append(city)
                var keys = Set<String>()
                for group in members {
                    for record in group.records {
                        if let key = GeoMapCityAggregate.normalizedName(record.place.cityName) { keys.insert(key) }
                    }
                    if let key = GeoMapCityAggregate.normalizedName(localizedNames[group.key]) { keys.insert(key) }
                }
                nameKeysByCityID[city.id] = keys
            }
        }
        cities.sort {
            if $0.cupsCount != $1.cupsCount { return $0.cupsCount > $1.cupsCount }
            let byName = $0.name.localizedStandardCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.id < $1.id
        }

        var cityIDByRecordID: [UUID: String] = [:]
        var positionByCityID: [String: Int] = [:]
        for (position, city) in cities.enumerated() {
            positionByCityID[city.id] = position
            for recordID in city.recordIDs { cityIDByRecordID[recordID] = city.id }
        }

        return CityIndex(
            cities: cities,
            nameGroups: nameGroups,
            cityIDByRecordID: cityIDByRecordID,
            positionByCityID: positionByCityID,
            nameKeysByCityID: nameKeysByCityID
        )
    }

    public func cityID(forRecordID id: UUID) -> String? {
        cityIDByRecordID[id]
    }

    public func city(id: String) -> GeoMapCity? {
        positionByCityID[id].map { cities[$0] }
    }

    /// Maps a persisted city filter back to a current id. Ids change when
    /// groups merge or split; filters saved before C132 hold the raw city
    /// name. Both resolve through the names each city has seen. `nil`
    /// when no city matches any more.
    public func resolveCityFilterValue(_ value: String) -> String? {
        if positionByCityID[value] != nil { return value }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        let country: String?
        let rawName: String
        if parts.count >= 2, parts[0].count <= 2, parts[0].allSatisfy({ $0.isASCII && $0.isLetter }) {
            country = String(parts[0])
            rawName = String(parts[1])
        } else {
            country = nil
            rawName = value
        }
        guard let key = GeoMapCityAggregate.normalizedName(rawName) else { return nil }
        return cities.first { city in
            (country == nil || city.countryCode == country)
                && nameKeysByCityID[city.id]?.contains(key) == true
        }?.id
    }

    /// Uppercased ISO code, or "" for records the geocoder gave no country.
    static func countryKey(_ raw: String?) -> String {
        raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
    }

    // MARK: - Steps

    private struct SpellingGroup {
        let key: String
        /// Oldest first.
        var records: [Record]

        var newest: Record { records[records.count - 1] }

        var centroid: Location.Coordinates {
            let n = Double(records.count)
            let lat = records.reduce(0) { $0 + $1.place.coordinates.latitude } / n
            let lon = records.reduce(0) { $0 + $1.place.coordinates.longitude } / n
            return Location.Coordinates(latitude: lat, longitude: lon)
        }
    }

    /// Step 1. Ordinals follow first visit, so a group keeps its key as
    /// long as its oldest record stays.
    private static func spellingGroups(_ records: [Record], country: String) -> [SpellingGroup] {
        var byName: [String: [Record]] = [:]
        for record in records {
            guard let name = GeoMapCityAggregate.normalizedName(record.place.cityName) else { continue }
            byName[name, default: []].append(record)
        }
        var groups: [SpellingGroup] = []
        for name in byName.keys.sorted() {
            let sorted = (byName[name] ?? []).sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
            var split: [[Record]] = []
            var centroids: [Location.Coordinates] = []
            for record in sorted {
                if let index = centroids.firstIndex(where: {
                    $0.distance(to: record.place.coordinates) <= GeoMapCityAggregate.sameNameRadiusMeters
                }) {
                    split[index].append(record)
                    let n = Double(split[index].count)
                    let lat = split[index].reduce(0) { $0 + $1.place.coordinates.latitude } / n
                    let lon = split[index].reduce(0) { $0 + $1.place.coordinates.longitude } / n
                    centroids[index] = Location.Coordinates(latitude: lat, longitude: lon)
                } else {
                    split.append([record])
                    centroids.append(record.place.coordinates)
                }
            }
            for (ordinal, members) in split.enumerated() {
                let key = ordinal == 0 ? "\(country):\(name)" : "\(country):\(name):\(ordinal)"
                groups.append(SpellingGroup(key: key, records: members))
            }
        }
        return groups
    }

    /// Step 2. Union of groups with the same geocoded name within the
    /// namesake radius.
    private static func merge(_ groups: [SpellingGroup], localizedNames: [String: String]) -> [[SpellingGroup]] {
        var parent = Array(groups.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { i = parent[i] }
            return i
        }
        let names = groups.map { GeoMapCityAggregate.normalizedName(localizedNames[$0.key]) }
        let centroids = groups.map(\.centroid)
        for i in groups.indices {
            guard let name = names[i] else { continue }
            for j in groups.indices where j > i && names[j] == name {
                if centroids[i].distance(to: centroids[j]) <= GeoMapCityAggregate.sameNameRadiusMeters {
                    parent[root(j)] = root(i)
                }
            }
        }
        var byRoot: [Int: [SpellingGroup]] = [:]
        var order: [Int] = []
        for i in groups.indices {
            let r = root(i)
            if byRoot[r] == nil { order.append(r) }
            byRoot[r, default: []].append(groups[i])
        }
        return order.compactMap { byRoot[$0] }
    }

    /// Id and name come from the biggest group (ties by key), so a city
    /// keeps its id when a smaller spelling joins it.
    private static func makeCity(
        _ members: [SpellingGroup],
        country: String,
        localizedNames: [String: String]
    ) -> GeoMapCity {
        let lead = members.min {
            if $0.records.count != $1.records.count { return $0.records.count > $1.records.count }
            return $0.key < $1.key
        } ?? members[0]
        let records = members.flatMap(\.records)
        let localized = localizedNames[lead.key]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (localized?.isEmpty == false ? localized : nil) ?? mostUsedSpelling(records)
        let n = Double(records.count)
        let dates = records.map(\.date)
        return GeoMapCity(
            id: lead.key,
            name: name,
            countryCode: country,
            coordinates: Location.Coordinates(
                latitude: records.reduce(0) { $0 + $1.place.coordinates.latitude } / n,
                longitude: records.reduce(0) { $0 + $1.place.coordinates.longitude } / n
            ),
            cupsCount: records.count,
            recordIDs: records
                .sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
                .map(\.id),
            firstVisit: dates.min() ?? .distantPast,
            lastVisit: dates.max() ?? .distantPast
        )
    }

    /// Ties alphabetical.
    private static func mostUsedSpelling(_ records: [Record]) -> String {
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
