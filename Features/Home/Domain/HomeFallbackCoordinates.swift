import Foundation

/// Resolves a sensible map-center for the AddRecord flow when the user
/// has neither granted location permission nor opened the form before.
///
/// The detail map needs *some* coordinate to seed its camera, and
/// dropping the user in the middle of the Atlantic ("(0, 0)") looks
/// broken. We default to the user's profile country's capital so the
/// first pan is short — and tap into a hand-curated table because the
/// alternative (geocoding the country code at runtime) would block
/// the screen launch on a CLGeocoder hop.
///
/// The list intentionally stays short (~50 entries covering the most
/// populous user bases). Anything not in the table falls back to a
/// London-area neutral coordinate, which is also the global fallback
/// `AddRecordViewModel` ships with — keeps behaviour consistent with
/// what shipped in C27 when no profile country was available.
public enum HomeFallbackCoordinates {

    /// London centre — sole hard-coded global fallback. Chosen because
    /// the existing `AddRecordViewModel` default uses the same value
    /// (51.5125, -0.1240), so swapping in the country-aware lookup
    /// doesn't change behaviour for unlisted regions.
    public static let global = Location.Coordinates(latitude: 51.5125, longitude: -0.1240)

    /// Looks up an approximate capital coordinate for the given ISO
    /// alpha-2 country code. Returns `global` when the code is empty
    /// or not in the table.
    public static func forCountry(_ code: String) -> Location.Coordinates {
        let key = code.uppercased()
        guard !key.isEmpty, let coords = capitals[key] else {
            return global
        }
        return coords
    }

    /// Hand-curated capital coordinates. Keep alphabetical for review.
    /// Values are approximate (city centre, ~3-decimal precision).
    private static let capitals: [String: Location.Coordinates] = [
        "AE": .init(latitude: 24.4539, longitude: 54.3773),  // Abu Dhabi
        "AR": .init(latitude: -34.6037, longitude: -58.3816), // Buenos Aires
        "AT": .init(latitude: 48.2082, longitude: 16.3738),   // Vienna
        "AU": .init(latitude: -35.2809, longitude: 149.1300), // Canberra
        "BE": .init(latitude: 50.8503, longitude: 4.3517),    // Brussels
        "BR": .init(latitude: -15.7942, longitude: -47.8822), // Brasília
        "BY": .init(latitude: 53.9006, longitude: 27.5590),   // Minsk
        "CA": .init(latitude: 45.4215, longitude: -75.6972),  // Ottawa
        "CH": .init(latitude: 46.9480, longitude: 7.4474),    // Bern
        "CL": .init(latitude: -33.4489, longitude: -70.6693), // Santiago
        "CN": .init(latitude: 39.9042, longitude: 116.4074),  // Beijing
        "CO": .init(latitude: 4.7110, longitude: -74.0721),   // Bogotá
        "CZ": .init(latitude: 50.0755, longitude: 14.4378),   // Prague
        "DE": .init(latitude: 52.5200, longitude: 13.4050),   // Berlin
        "DK": .init(latitude: 55.6761, longitude: 12.5683),   // Copenhagen
        "EG": .init(latitude: 30.0444, longitude: 31.2357),   // Cairo
        "ES": .init(latitude: 40.4168, longitude: -3.7038),   // Madrid
        "FI": .init(latitude: 60.1699, longitude: 24.9384),   // Helsinki
        "FR": .init(latitude: 48.8566, longitude: 2.3522),    // Paris
        "GB": .init(latitude: 51.5074, longitude: -0.1278),   // London
        "GR": .init(latitude: 37.9838, longitude: 23.7275),   // Athens
        "HK": .init(latitude: 22.3193, longitude: 114.1694),  // Hong Kong
        "ID": .init(latitude: -6.2088, longitude: 106.8456),  // Jakarta
        "IE": .init(latitude: 53.3498, longitude: -6.2603),   // Dublin
        "IL": .init(latitude: 31.7683, longitude: 35.2137),   // Jerusalem
        "IN": .init(latitude: 28.6139, longitude: 77.2090),   // New Delhi
        "IT": .init(latitude: 41.9028, longitude: 12.4964),   // Rome
        "JP": .init(latitude: 35.6762, longitude: 139.6503),  // Tokyo
        "KR": .init(latitude: 37.5665, longitude: 126.9780),  // Seoul
        "KZ": .init(latitude: 51.1605, longitude: 71.4704),   // Astana
        "MX": .init(latitude: 19.4326, longitude: -99.1332),  // Mexico City
        "MY": .init(latitude: 3.1390, longitude: 101.6869),   // Kuala Lumpur
        "NL": .init(latitude: 52.3676, longitude: 4.9041),    // Amsterdam
        "NO": .init(latitude: 59.9139, longitude: 10.7522),   // Oslo
        "NZ": .init(latitude: -41.2865, longitude: 174.7762), // Wellington
        "PE": .init(latitude: -12.0464, longitude: -77.0428), // Lima
        "PH": .init(latitude: 14.5995, longitude: 120.9842),  // Manila
        "PL": .init(latitude: 52.2297, longitude: 21.0122),   // Warsaw
        "PT": .init(latitude: 38.7223, longitude: -9.1393),   // Lisbon
        "RO": .init(latitude: 44.4268, longitude: 26.1025),   // Bucharest
        "RU": .init(latitude: 55.7558, longitude: 37.6173),   // Moscow
        "SA": .init(latitude: 24.7136, longitude: 46.6753),   // Riyadh
        "SE": .init(latitude: 59.3293, longitude: 18.0686),   // Stockholm
        "SG": .init(latitude: 1.3521, longitude: 103.8198),   // Singapore
        "TH": .init(latitude: 13.7563, longitude: 100.5018),  // Bangkok
        "TR": .init(latitude: 39.9334, longitude: 32.8597),   // Ankara
        "TW": .init(latitude: 25.0330, longitude: 121.5654),  // Taipei
        "UA": .init(latitude: 50.4501, longitude: 30.5234),   // Kyiv
        "US": .init(latitude: 38.9072, longitude: -77.0369),  // Washington, DC
        "VN": .init(latitude: 21.0285, longitude: 105.8542),  // Hanoi
        "ZA": .init(latitude: -25.7461, longitude: 28.1881),  // Pretoria
    ]
}
