import Foundation

/// Which city every record belongs to, across all countries.
///
/// `cityName` is stored in the device language of the moment, so the
/// same city arrives as "Paris" and "Париж". Counting or grouping by the
/// raw string splits one city in two. Every surface that counts or
/// groups cities (GeoStats, country sheet, Charts, Home) reads this
/// index instead, which runs `GeoMapCityAggregate`'s merge per country.
///
/// Display names here are the most used stored spelling;
/// `CityNameDirectory` swaps in the device-language name when known.
///
/// Built from **all** records, not a period slice, so a city keeps one
/// id however the user filters. Records with no city name and no named
/// city within `GeoMapCityAggregate.mergeRadiusMeters` belong to no city.
public struct CityIndex: Equatable, Sendable {

    /// Most cups first, ties by name.
    public let cities: [GeoMapCity]

    private let cityIDByRecordID: [UUID: String]
    private let positionByCityID: [String: Int]
    /// Newest member record's point: always inside the city, unlike the
    /// mean of merged groups. Used to geocode the localised name.
    private let anchorByCityID: [String: Location.Coordinates]
    /// Normalised spellings seen per city, to re-resolve stale ids.
    private let nameKeysByCityID: [String: Set<String>]

    public static let empty = CityIndex(
        cities: [],
        cityIDByRecordID: [:],
        positionByCityID: [:],
        anchorByCityID: [:],
        nameKeysByCityID: [:]
    )

    public static func build(records: [Record], now: Date) -> CityIndex {
        var byCountry: [String: [Record]] = [:]
        var recordByID: [UUID: Record] = [:]
        for record in records where record.date <= now {
            byCountry[countryKey(record.place.countryCode), default: []].append(record)
            recordByID[record.id] = record
        }

        var cities: [GeoMapCity] = []
        for code in byCountry.keys.sorted() {
            cities += GeoMapCityAggregate.cities(of: byCountry[code] ?? [], countryCode: code).cities
        }
        cities.sort {
            if $0.cupsCount != $1.cupsCount { return $0.cupsCount > $1.cupsCount }
            let byName = $0.name.localizedStandardCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.id < $1.id
        }

        var cityIDByRecordID: [UUID: String] = [:]
        var positionByCityID: [String: Int] = [:]
        var anchorByCityID: [String: Location.Coordinates] = [:]
        var nameKeysByCityID: [String: Set<String>] = [:]
        for (position, city) in cities.enumerated() {
            positionByCityID[city.id] = position
            var keys = Set<String>()
            for recordID in city.recordIDs {
                cityIDByRecordID[recordID] = city.id
                if let key = GeoMapCityAggregate.normalizedName(recordByID[recordID]?.place.cityName) {
                    keys.insert(key)
                }
            }
            nameKeysByCityID[city.id] = keys
            if let newest = city.recordIDs.first.flatMap({ recordByID[$0] }) {
                anchorByCityID[city.id] = newest.place.coordinates
            }
        }

        return CityIndex(
            cities: cities,
            cityIDByRecordID: cityIDByRecordID,
            positionByCityID: positionByCityID,
            anchorByCityID: anchorByCityID,
            nameKeysByCityID: nameKeysByCityID
        )
    }

    public func cityID(forRecordID id: UUID) -> String? {
        cityIDByRecordID[id]
    }

    public func city(id: String) -> GeoMapCity? {
        positionByCityID[id].map { cities[$0] }
    }

    public func anchor(forCityID id: String) -> Location.Coordinates? {
        anchorByCityID[id]
    }

    /// Maps a persisted city filter back to a current id. Ids follow the
    /// most used spelling, so they move when that flips ("FR:paris" →
    /// "FR:париж"); filters saved before C132 hold the raw city name.
    /// Both resolve through the spellings each city has seen. `nil` when
    /// no city matches any more.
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
}
