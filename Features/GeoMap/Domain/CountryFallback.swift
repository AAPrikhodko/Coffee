import Foundation

/// Fills in the country when Apple Maps gave none (C153): Kosovo comes
/// back without a code in every language, and a pin saved offline has
/// no address at all. Works from the bundled shapes, without network.
///
/// The shapes are simplified, so near a border they can be wrong by a
/// few kilometres. There the country stays empty rather than guessed.
public enum CountryFallback {

    static let borderMarginMeters: Double = 5_000

    public static func countryCode(
        at coordinates: Location.Coordinates,
        in geometries: [CountryGeometry]
    ) -> String? {
        guard let code = CountryHitTest.resolveCountry(at: coordinates, in: geometries) else { return nil }
        let latitudeStep = borderMarginMeters / 111_000
        let longitudeStep = latitudeStep / max(cos(coordinates.latitude * .pi / 180), 0.01)
        for step in 0..<8 {
            let angle = Double(step) * .pi / 4
            let neighbour = CountryHitTest.resolveCountry(
                at: Location.Coordinates(
                    latitude: coordinates.latitude + latitudeStep * sin(angle),
                    longitude: coordinates.longitude + longitudeStep * cos(angle)
                ),
                in: geometries
            )
            // `nil` is the sea: a coast is not a border.
            if let neighbour, neighbour != code { return nil }
        }
        return code
    }
}

extension Location.Place {
    /// The same place with the country filled in; a known country stays.
    func fillingCountry(from repository: CountryGeometryRepository) async -> Location.Place {
        guard (countryCode ?? "").isEmpty,
              let geometries = try? await repository.loadAll(),
              let code = CountryFallback.countryCode(at: coordinates, in: geometries)
        else { return self }
        return Location.Place(
            id: id,
            name: name,
            coordinates: coordinates,
            address: address,
            cityName: cityName,
            countryCode: code,
            placeTypeID: placeTypeID,
            mapItemID: mapItemID
        )
    }
}
