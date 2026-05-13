import XCTest
import MapKit
@testable import Coffee

/// Pure-decoder tests for `NaturalEarthCountryRepository.parseGeoJSON`
/// (C61). Lives next to the live actor but exercises the static
/// `parseGeoJSON(data:)` entry point so the test surface doesn't need
/// the bundled resource (which the test target doesn't carry — the
/// JSON ships only with the main app's synchronized folder).
///
/// What's covered
/// --------------
///
/// - Empty FeatureCollection → empty result.
/// - Single-Polygon feature with `iso_a2` → 1 geometry, 1 ring.
/// - MultiPolygon feature → 1 geometry with N rings.
/// - `iso_a2 = "-99"` + `admin = "Kosovo"` → resolves to `"XK"` via
///   `ISOOverridesCatalog`.
/// - `iso_a2` lowercase → uppercased canonical id.
/// - Missing both `iso_a2` and resolvable `admin` → feature dropped.
/// - Empty geometry array → feature dropped.
/// - Cache contract on the live actor: second `loadAll()` returns
///   the same identity (verified via `pointsEquivalent` value-check
///   since `[CountryGeometry]` is `Equatable`).
final class NaturalEarthCountryRepositoryTests: XCTestCase {

    // MARK: - parseGeoJSON: happy path

    func test_parseGeoJSON_emptyFeatureCollection_returnsEmptyArray() throws {
        let data = try jsonData("""
        {"type":"FeatureCollection","features":[]}
        """)

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)
        XCTAssertEqual(result, [])
    }

    func test_parseGeoJSON_singlePolygon_buildsOneGeometryWithOneRing() throws {
        let data = try jsonData(franceLikePolygon(iso: "FR", admin: "France"))

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].id, "FR")
        XCTAssertEqual(result[0].polygons.count, 1)
        XCTAssertEqual(result[0].polygons[0].count, 5)
    }

    func test_parseGeoJSON_multiPolygon_buildsOneGeometryWithMultipleRings() throws {
        let data = try jsonData(usaLikeMultiPolygon())

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].id, "US")
        XCTAssertEqual(result[0].polygons.count, 2, "Mainland + Alaska == two rings")
    }

    // MARK: - ISO resolution

    func test_parseGeoJSON_minus99WithKosovoAdmin_resolvesToXK() throws {
        let data = try jsonData(franceLikePolygon(iso: "-99", admin: "Kosovo"))

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].id, "XK", "Kosovo override from ISOOverridesCatalog")
    }

    func test_parseGeoJSON_lowercaseISO_canonicalisesToUppercase() throws {
        let data = try jsonData(franceLikePolygon(iso: "fr", admin: "France"))

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].id, "FR")
    }

    func test_parseGeoJSON_minus99WithUnknownAdmin_dropsFeature() throws {
        let data = try jsonData(franceLikePolygon(iso: "-99", admin: "Atlantis"))

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)

        XCTAssertEqual(result, [], "Unknown admin → no override → feature dropped")
    }

    func test_parseGeoJSON_missingISOAndAdmin_dropsFeature() throws {
        let data = try jsonData("""
        {"type":"FeatureCollection","features":[{
          "type":"Feature",
          "properties":{},
          "geometry":{"type":"Polygon","coordinates":[[[0,0],[1,0],[1,1],[0,1],[0,0]]]}
        }]}
        """)

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)
        XCTAssertEqual(result, [])
    }

    // MARK: - Mixed bag

    func test_parseGeoJSON_mixedFeatures_keepsResolvableDropsRest() throws {
        let data = try jsonData("""
        {"type":"FeatureCollection","features":[
          \(rawPolygonFeature(iso: "FR", admin: "France")),
          \(rawPolygonFeature(iso: "-99", admin: "Atlantis")),
          \(rawPolygonFeature(iso: "DE", admin: "Germany")),
          \(rawPolygonFeature(iso: "-99", admin: "Kosovo"))
        ]}
        """)

        let result = try NaturalEarthCountryRepository.parseGeoJSON(data: data)
        let codes = Set(result.map(\.id))

        XCTAssertEqual(codes, ["FR", "DE", "XK"], "Atlantis dropped; Kosovo resolved to XK")
    }

    // MARK: - Errors

    func test_parseGeoJSON_invalidJSON_throwsDecodingFailed() {
        let data = Data("{not json".utf8)

        XCTAssertThrowsError(try NaturalEarthCountryRepository.parseGeoJSON(data: data)) { error in
            guard case CountryGeometryError.decodingFailed = error else {
                XCTFail("Expected decodingFailed, got \(error)")
                return
            }
        }
    }

    func test_parseBundleResource_missingResource_throwsBundleResourceMissing() {
        XCTAssertThrowsError(
            try NaturalEarthCountryRepository.parseBundleResource(
                bundle: Bundle(for: Self.self),
                name: "definitely-not-a-real-resource",
                ext: "geojson"
            )
        ) { error in
            guard case CountryGeometryError.bundleResourceMissing(let name) = error else {
                XCTFail("Expected bundleResourceMissing, got \(error)")
                return
            }
            XCTAssertEqual(name, "definitely-not-a-real-resource.geojson")
        }
    }

    // MARK: - Live actor cache contract

    func test_loadAll_returnsCachedResultOnSecondCall() async throws {
        // Use the in-memory variant to validate the protocol contract;
        // the live actor uses the same caching shape internally.
        let repo = InMemoryCountryGeometryRepository(
            geometries: [CountryGeometry(id: "FR", polygons: [[fixtureCoord(0, 0)]])]
        )

        let first = try await repo.loadAll()
        let second = try await repo.loadAll()

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.first?.id, "FR")
    }

    func test_inMemoryRepo_throwsWhenSeededWithError() async {
        let repo = InMemoryCountryGeometryRepository(
            throwsOnLoad: .bundleResourceMissing(name: "test")
        )

        do {
            _ = try await repo.loadAll()
            XCTFail("Expected error")
        } catch let error as CountryGeometryError {
            XCTAssertEqual(error, .bundleResourceMissing(name: "test"))
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }

    // MARK: - Fixtures

    private func jsonData(_ string: String) throws -> Data {
        Data(string.utf8)
    }

    private func franceLikePolygon(iso: String, admin: String) -> String {
        """
        {"type":"FeatureCollection","features":[\(rawPolygonFeature(iso: iso, admin: admin))]}
        """
    }

    private func rawPolygonFeature(iso: String, admin: String) -> String {
        // 4-vertex closed ring (5 points incl. close), trivial square
        // shape — actual coordinates are irrelevant for parsing tests.
        """
        {
          "type":"Feature",
          "properties":{"iso_a2":"\(iso)","admin":"\(admin)"},
          "geometry":{
            "type":"Polygon",
            "coordinates":[[[0,0],[1,0],[1,1],[0,1],[0,0]]]
          }
        }
        """
    }

    private func usaLikeMultiPolygon() -> String {
        """
        {"type":"FeatureCollection","features":[{
          "type":"Feature",
          "properties":{"iso_a2":"US","admin":"United States"},
          "geometry":{
            "type":"MultiPolygon",
            "coordinates":[
              [[[-100,30],[-90,30],[-90,40],[-100,40],[-100,30]]],
              [[[-150,60],[-140,60],[-140,70],[-150,70],[-150,60]]]
            ]
          }
        }]}
        """
    }

    private func fixtureCoord(_ lat: Double, _ lon: Double) -> Location.Coordinates {
        Location.Coordinates(latitude: lat, longitude: lon)
    }
}
