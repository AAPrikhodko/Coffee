import XCTest
import CoreLocation
@testable import Coffee

// MARK: - Coordinates

final class LocationCoordinatesTests: XCTestCase {

    func test_init_clampsLatitudeToValidRange() {
        XCTAssertEqual(Location.Coordinates(latitude: 95, longitude: 0).latitude, 90)
        XCTAssertEqual(Location.Coordinates(latitude: -120, longitude: 0).latitude, -90)
    }

    func test_init_normalisesLongitudeAcrossAntimeridian() {
        XCTAssertEqual(Location.Coordinates(latitude: 0, longitude: 185).longitude, -175, accuracy: 1e-9)
        XCTAssertEqual(Location.Coordinates(latitude: 0, longitude: -185).longitude, 175, accuracy: 1e-9)
    }

    func test_init_keepsValidLongitudeUnchanged() {
        XCTAssertEqual(Location.Coordinates(latitude: 51.5, longitude: -0.12).longitude, -0.12, accuracy: 1e-9)
    }

    func test_init_fromCLLocationCoordinate2D() {
        let cl = CLLocationCoordinate2D(latitude: 40.7, longitude: -74.0)
        let coords = Location.Coordinates(cl)
        XCTAssertEqual(coords.latitude, 40.7, accuracy: 1e-9)
        XCTAssertEqual(coords.longitude, -74.0, accuracy: 1e-9)
    }

    func test_clCoordinate_roundtripsValues() {
        let coords = Location.Coordinates(latitude: 35.6, longitude: 139.7)
        let cl = coords.clCoordinate
        XCTAssertEqual(cl.latitude, 35.6, accuracy: 1e-9)
        XCTAssertEqual(cl.longitude, 139.7, accuracy: 1e-9)
    }

    func test_distance_betweenKnownPoints() {
        // London → Paris ≈ 344 km. We allow generous slack since we
        // depend on Apple's spherical-earth model; just verify the
        // value is in the right ballpark.
        let london = Location.Coordinates(latitude: 51.5074, longitude: -0.1278)
        let paris = Location.Coordinates(latitude: 48.8566, longitude: 2.3522)
        let metres = london.distance(to: paris)
        XCTAssertGreaterThan(metres, 300_000)
        XCTAssertLessThan(metres, 400_000)
    }

    func test_codable_roundTrip() throws {
        let original = Location.Coordinates(latitude: 51.5, longitude: -0.12)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Location.Coordinates.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}

// MARK: - Place

final class LocationPlaceTests: XCTestCase {

    func test_init_uppercasesCountryCode() {
        let place = Location.Place(
            coordinates: .init(latitude: 0, longitude: 0),
            address: "x",
            countryCode: "gb",
            placeTypeID: "cafe"
        )
        XCTAssertEqual(place.countryCode, "GB")
    }

    func test_init_blankMapItemIDBecomesNil() {
        let place = Location.Place(
            coordinates: .init(latitude: 0, longitude: 0),
            address: "x",
            placeTypeID: "cafe",
            mapItemID: "  "
        )
        XCTAssertNil(place.mapItemID)
    }

    func test_codable_roundTripsMapItemID() throws {
        let original = Location.Place(
            coordinates: .init(latitude: 41.7, longitude: 44.8),
            address: "Tbilisi",
            placeTypeID: "cafe",
            mapItemID: "IABC"
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Location.Place.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_codable_decodesLegacyPlaceWithoutMapItemID() throws {
        let json = """
        {"id":"00000000-0000-0000-0000-000000000001","coordinates":{"latitude":1,"longitude":2},"address":"x","placeTypeID":"cafe"}
        """
        let decoded = try JSONDecoder().decode(Location.Place.self, from: Data(json.utf8))
        XCTAssertNil(decoded.mapItemID)
    }

    func test_init_keepsNilCountryCodeAsNil() {
        let place = Location.Place(
            coordinates: .init(latitude: 0, longitude: 0),
            address: "x",
            countryCode: nil,
            placeTypeID: "cafe"
        )
        XCTAssertNil(place.countryCode)
    }

    func test_displayTitle_prefersName() {
        let place = Location.Place(
            name: "Monmouth Coffee",
            coordinates: .init(latitude: 0, longitude: 0),
            address: "27 Monmouth St, London",
            placeTypeID: "cafe"
        )
        XCTAssertEqual(place.displayTitle, "Monmouth Coffee")
    }

    func test_displayTitle_fallsBackToFirstAddressLine_whenNameIsNil() {
        let place = Location.Place(
            coordinates: .init(latitude: 0, longitude: 0),
            address: "27 Monmouth St, London, UK",
            placeTypeID: "cafe"
        )
        XCTAssertEqual(place.displayTitle, "27 Monmouth St")
    }

    func test_displayTitle_fallsBackToAddress_whenNameIsEmpty() {
        let place = Location.Place(
            name: "",
            coordinates: .init(latitude: 0, longitude: 0),
            address: "Some Place",
            placeTypeID: "cafe"
        )
        XCTAssertEqual(place.displayTitle, "Some Place")
    }

    func test_codable_roundTripsAllFields() throws {
        let original = Location.Place.fixture
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Location.Place.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_codable_normalizesLowercaseCountryCodeOnDecode() throws {
        let json = """
        {
            "id": "00000000-0000-0000-0000-000000000001",
            "coordinates": { "latitude": 0, "longitude": 0 },
            "address": "x",
            "countryCode": "gb",
            "placeTypeID": "cafe"
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(Location.Place.self, from: json)
        XCTAssertEqual(decoded.countryCode, "GB")
    }
}

// MARK: - GeocodedAddress

final class LocationGeocodedAddressTests: XCTestCase {

    func test_init_uppercasesCountryCode() {
        let address = Location.GeocodedAddress(
            formattedAddress: "x",
            countryCode: "us"
        )
        XCTAssertEqual(address.countryCode, "US")
    }

    func test_fixture_isWellFormed() {
        let address = Location.GeocodedAddress.fixture
        XCTAssertFalse(address.formattedAddress.isEmpty)
        XCTAssertEqual(address.countryCode, "GB")
    }
}

// MARK: - Mock

final class LocationGeocodingServiceMockTests: XCTestCase {

    func test_mock_returnsLookupResult() async throws {
        let mock = Location.GeocodingServiceMock(
            lookup: { _ in
                Location.GeocodedAddress(
                    formattedAddress: "Custom Address",
                    countryCode: "JP"
                )
            }
        )
        let result = try await mock.reverseGeocode(
            coordinates: .init(latitude: 35.6, longitude: 139.7),
            locale: .init(identifier: "en_US")
        )
        XCTAssertEqual(result.formattedAddress, "Custom Address")
        XCTAssertEqual(result.countryCode, "JP")
    }

    func test_mock_recordsCalls() async throws {
        let mock = Location.GeocodingServiceMock()
        let coord1 = Location.Coordinates(latitude: 1, longitude: 2)
        let coord2 = Location.Coordinates(latitude: 3, longitude: 4)
        _ = try await mock.reverseGeocode(coordinates: coord1, locale: .current)
        _ = try await mock.reverseGeocode(coordinates: coord2, locale: .current)
        XCTAssertEqual(mock.recorder.calls, [coord1, coord2])
    }

    func test_mock_throwsConfiguredFailure() async {
        let mock = Location.GeocodingServiceMock(failure: .networkUnavailable)
        do {
            _ = try await mock.reverseGeocode(
                coordinates: .init(latitude: 0, longitude: 0),
                locale: .current
            )
            XCTFail("expected throw")
        } catch let error as Location.GeocodingError {
            XCTAssertEqual(error, .networkUnavailable)
        } catch {
            XCTFail("unexpected error type: \(error)")
        }
    }
}

// MARK: - Live geocoder timeout (C38.1)

/// Regression coverage for C38.1 — a previously unbounded
/// `CLGeocoder.reverseGeocodeLocation` call could hang the
/// AddRecord map indefinitely (e.g. when MapKit's GeoServices
/// daemon was throttled by past failures on the simulator).
/// `LiveGeocodingService` now races the geocoder against a
/// deadline; the test asserts the deadline is honoured.
final class LiveGeocodingServiceTimeoutTests: XCTestCase {

    /// Pathologically short deadline (50ms) must surface as a bounded
    /// completion regardless of whether `CLGeocoder` cooperates. We
    /// don't assert success vs failure — either outcome is valid
    /// (a cached hit could plausibly beat 50ms, though in practice
    /// the timeout race wins), and both prove the call returned.
    /// What we DO assert: the call completed in well under the
    /// default 6s timeout. If this test ever exceeds a couple of
    /// seconds, the timeout wiring has regressed.
    func test_reverseGeocode_respectsTimeout() async {
        let service = Location.LiveGeocodingService(timeout: .milliseconds(50))
        let start = Date()
        _ = try? await service.reverseGeocode(
            coordinates: Location.Coordinates(latitude: 51.5, longitude: -0.12),
            locale: .current
        )
        let elapsed = Date().timeIntervalSince(start)
        // 1.5s is generous — gives room for CI cold-start jitter
        // and the first-time CoreLocation stack initialisation.
        // The actual timeout is 50ms; anything close to that
        // confirms the fix is wired up. Anything near the default
        // 6s would mean the race never engaged.
        XCTAssertLessThan(elapsed, 1.5, "Geocode call exceeded its 50ms timeout — race not honored")
    }
}
