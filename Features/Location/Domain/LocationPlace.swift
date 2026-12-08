import Foundation

extension Location {
    /// A place where a coffee was consumed: every record references
    /// exactly one. `Place` carries enough information to:
    ///
    /// 1. Render a pin on the map (`coordinates`).
    /// 2. Display the place to the user (`name`, `address`).
    /// 3. Aggregate by country / city in stats (`countryCode`, `cityName`).
    /// 4. Filter and search by category (`placeTypeID`).
    ///
    /// `placeTypeID` is a foreign key into `CatalogPlaceType`. Storing the
    /// id (a string like `"cafe"`) instead of the struct keeps records
    /// resilient to catalog changes — renaming a place type never
    /// invalidates historical records.
    public struct Place: Identifiable, Equatable, Hashable, Sendable, Codable {
        /// Stable identity. Generated client-side at the moment the
        /// place is created from a map pin / search result so the same
        /// place can be referenced before it round-trips through Firestore.
        public let id: UUID
        /// Optional point-of-interest name, when one is known
        /// (`"Starbucks Reserve"`). Free-text addresses without a
        /// business name leave this `nil`.
        public let name: String?
        public let coordinates: Location.Coordinates
        /// Full formatted street address as returned by the geocoder
        /// (`"123 Main St, Springfield, IL, USA"`). Always non-empty.
        public let address: String
        /// Locality the place sits in (`"Springfield"`). Optional —
        /// some geocoded results don't supply it (rural points, parks).
        public let cityName: String?
        /// ISO 3166-1 alpha-2 country code (`"US"`, `"RU"`). Optional
        /// for the same reason — geocoding may fail to resolve country
        /// near borders / in international waters / in tests.
        public let countryCode: String?
        /// Foreign key into `CatalogPlaceType`. Resolution happens at
        /// render time via `AppCatalogs.placeType(id:)`.
        public let placeTypeID: String
        /// Apple Maps point-of-interest identifier
        /// (`MKMapItem.identifier.rawValue`, iOS 18+) when the place
        /// came from a MapKit search or nearby-POI result (C134).
        /// Stable across users and app launches, so future community
        /// features (café pages) can tell that two users' records are
        /// the same venue without fuzzy name + distance matching.
        /// `nil` for map-tap / reverse-geocoded points, the capital
        /// fallback, and every record saved before C134.
        public let mapItemID: String?

        public init(
            id: UUID = UUID(),
            name: String? = nil,
            coordinates: Location.Coordinates,
            address: String,
            cityName: String? = nil,
            countryCode: String? = nil,
            placeTypeID: String,
            mapItemID: String? = nil
        ) {
            self.id = id
            self.name = name
            self.coordinates = coordinates
            self.address = address
            self.cityName = cityName
            self.countryCode = countryCode?.uppercased()
            self.placeTypeID = placeTypeID
            let trimmedMapItemID = mapItemID?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.mapItemID = (trimmedMapItemID?.isEmpty ?? true) ? nil : trimmedMapItemID
        }

        // MARK: - Codable

        private enum CodingKeys: String, CodingKey {
            case id, name, coordinates, address, cityName, countryCode, placeTypeID, mapItemID
        }

        /// Custom decoder routes `countryCode` through the designated
        /// init so legacy data with lowercase codes round-trips into the
        /// canonical uppercase form (same approach as `Money`).
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                id: try container.decode(UUID.self, forKey: .id),
                name: try container.decodeIfPresent(String.self, forKey: .name),
                coordinates: try container.decode(Location.Coordinates.self, forKey: .coordinates),
                address: try container.decode(String.self, forKey: .address),
                cityName: try container.decodeIfPresent(String.self, forKey: .cityName),
                countryCode: try container.decodeIfPresent(String.self, forKey: .countryCode),
                placeTypeID: try container.decode(String.self, forKey: .placeTypeID),
                mapItemID: try container.decodeIfPresent(String.self, forKey: .mapItemID)
            )
        }
    }
}

// MARK: - Convenience

extension Location.Place {
    /// Best display title: `name` when available, otherwise the first
    /// line of the address. Used by list rows and map callouts.
    public var displayTitle: String {
        if let name, !name.isEmpty { return name }
        return address.split(separator: ",", maxSplits: 1).first.map(String.init) ?? address
    }
}
