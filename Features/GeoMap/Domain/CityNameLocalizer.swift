import Foundation

/// City names in the device language (C119; every surface since C132
/// through `CityNameDirectory`).
///
/// `cityName` is stored in whatever language the device had at save
/// time, so one map can show "Berlin" next to "Гамбург". Records keep
/// their stored names; only the display is translated.
public protocol CityNameLocalizing: Sendable {
    /// `nil` when there is no better name than the stored one (geocoder
    /// failed, found no locality, or is rate-limited).
    func name(forCityID id: String, at coordinates: Location.Coordinates) async -> String?
}

/// Reverse-geocodes one point per city in the current locale and keeps
/// the answers on disk, keyed by language and city id, so a city costs
/// one request per language ever. A rate-limit pauses lookups for a
/// minute; the next records snapshot retries what is still missing.
public actor GeocodedCityNameLocalizer: CityNameLocalizing {

    /// v2 (C132.1): keys are `CityIndex` spelling groups. v1 keyed merged
    /// cities, whose anchor could sit in a neighbouring village.
    static let defaultsKey = "geoMap.localizedCityNames.v2"
    static let rateLimitPause: TimeInterval = 60

    private let geocoding: any Location.GeocodingService
    private let locale: Locale
    private let defaults: UserDefaults
    private let clock: @Sendable () -> Date

    /// "" marks a city the geocoder had no locality for.
    private var cache: [String: String]
    private var pausedUntil: Date?

    public init(
        geocoding: any Location.GeocodingService,
        locale: Locale = .current,
        defaults: UserDefaults = .standard,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.geocoding = geocoding
        self.locale = locale
        self.defaults = defaults
        self.clock = clock
        self.cache = defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }

    public func name(forCityID id: String, at coordinates: Location.Coordinates) async -> String? {
        let key = Self.cacheKey(cityID: id, locale: locale)
        if let cached = cache[key] { return cached.isEmpty ? nil : cached }
        if let pausedUntil, clock() < pausedUntil { return nil }

        do {
            let address = try await geocoding.reverseGeocode(coordinates: coordinates, locale: locale)
            let name = address.cityName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            cache[key] = name
            defaults.set(cache, forKey: Self.defaultsKey)
            return name.isEmpty ? nil : name
        } catch Location.GeocodingError.rateLimited {
            pausedUntil = clock().addingTimeInterval(Self.rateLimitPause)
            return nil
        } catch {
            return nil
        }
    }

    static func cacheKey(cityID: String, locale: Locale) -> String {
        "\(locale.language.languageCode?.identifier ?? "und")|\(cityID)"
    }
}

extension GeoMapCitySummary {

    /// Same summary with display names swapped in by city id, re-sorted
    /// with the aggregate's rule (most cups first, ties by name).
    public func renamingCities(_ names: [String: String]) -> GeoMapCitySummary {
        guard !names.isEmpty else { return self }
        let renamed = cities.map { city -> GeoMapCity in
            guard let name = names[city.id], !name.isEmpty, name != city.name else { return city }
            return GeoMapCity(
                id: city.id,
                name: name,
                countryCode: city.countryCode,
                coordinates: city.coordinates,
                cupsCount: city.cupsCount,
                recordIDs: city.recordIDs,
                firstVisit: city.firstVisit,
                lastVisit: city.lastVisit
            )
        }
        .sorted { lhs, rhs in
            if lhs.cupsCount != rhs.cupsCount { return lhs.cupsCount > rhs.cupsCount }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return GeoMapCitySummary(
            countryCode: countryCode,
            cities: renamed,
            cupsCount: cupsCount,
            unassignedCount: unassignedCount
        )
    }
}
