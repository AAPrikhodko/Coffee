import XCTest
@testable import Coffee

/// C153: one "same place" rule for awards, Home, the city sheet and
/// "In common with you".
final class PlaceIndexTests: XCTestCase {

    private static let start = Date(timeIntervalSince1970: 1_777_550_400)
    private static let base = Location.Coordinates(latitude: 41.7000, longitude: 44.8000)
    /// ~55 m north of `base`.
    private static let near = Location.Coordinates(latitude: 41.7005, longitude: 44.8000)
    /// ~1.1 km north of `base`.
    private static let far = Location.Coordinates(latitude: 41.7100, longitude: 44.8000)

    private func record(
        _ name: String?,
        _ address: String,
        id mapItemID: String? = nil,
        at coordinates: Location.Coordinates = base,
        day: Int = 0
    ) -> Record {
        Record.fixture(
            date: Self.start.addingTimeInterval(Double(day) * 86_400),
            place: Location.Place(
                name: name,
                coordinates: coordinates,
                address: address,
                cityName: "Tbilisi",
                countryCode: "GE",
                placeTypeID: "cafe",
                mapItemID: mapItemID
            )
        )
    }

    private func count(_ records: [Record]) -> Int {
        PlaceIndex(records: records).placeCount
    }

    func test_sameID_isOnePlace_whateverTheLanguage() {
        XCTAssertEqual(count([
            record("Fabrika", "8 Egnate Ninoshvili St, Tbilisi", id: "I1"),
            record("Фабрика", "ул. Эгнате Ниношвили, 8, Тбилиси", id: "I1")
        ]), 1)
    }

    func test_twoCafesAtOneAddress_areTwoPlaces() {
        XCTAssertEqual(count([record("Casa", "Mall 1", id: "I1"), record("Lab", "Mall 1", id: "I2")]), 2)
        XCTAssertEqual(count([record("Casa", "Mall 1"), record("Lab", "Mall 1")]), 2)
    }

    /// Records from before C134 have no id: the café must not split.
    func test_olderRecordWithoutID_joinsTheIdentifiedCafe() {
        let old = record("Casa", "1 High St", day: 0)
        let new = record("casa ", "High Street 1", id: "I1", at: Self.near, day: 5)
        let index = PlaceIndex(records: [new, old])
        XCTAssertEqual(index.placeCount, 1)
        XCTAssertEqual(index.mapItemID(forRecordID: old.id), "I1")
    }

    func test_chain_farApart_staysSeparate() {
        XCTAssertEqual(count([
            record("Starbucks", "A St", id: "I1"),
            record("Starbucks", "B St", at: Self.far)
        ]), 2)
        XCTAssertEqual(count([record("Starbucks", "A St"), record("Starbucks", "B St", at: Self.far)]), 2)
    }

    /// With two branches in reach the record goes to its own address.
    func test_chain_sameAddressBeatsDistance() {
        let old = record("Starbucks", "B St", at: Self.base)
        let index = PlaceIndex(records: [
            record("Starbucks", "A St", id: "I1", at: Self.base),
            record("Starbucks", "B St", id: "I2", at: Self.near),
            old
        ])
        XCTAssertEqual(index.mapItemID(forRecordID: old.id), "I2")
    }

    func test_unnamed_joinsTheOnlyPlaceAtItsAddress() {
        XCTAssertEqual(count([record("Casa", "1 High St", id: "I1"), record(nil, "1 high st")]), 1)
        XCTAssertEqual(
            count([record("Casa", "Mall 1", id: "I1"), record("Lab", "Mall 1", id: "I2"), record(nil, "Mall 1")]),
            3,
            "two cafés there, so the point can't be given to either"
        )
    }

    func test_noAddress_usesCoordinates() {
        XCTAssertEqual(count([record(nil, ""), record(nil, " "), record(nil, "", at: Self.far)]), 2)
    }

    func test_groupingDoesNotDependOnInputOrder() {
        let records = [
            record("Casa", "A", day: 1),
            record("Casa", "B", at: Self.near, day: 2),
            record(nil, "B", day: 3),
            record("Lab", "C", id: "I1", day: 4)
        ]
        let forward = PlaceIndex(records: records)
        let backward = PlaceIndex(records: records.reversed())
        for record in records {
            XCTAssertEqual(forward.placeID(forRecordID: record.id), backward.placeID(forRecordID: record.id))
        }
        XCTAssertEqual(forward.placeCount, 2)
    }

    // MARK: - Everyone asks the same rule

    func test_awardCityAndCommonality_agree() {
        let old = record("Casa", "Mall 1", day: 0)
        let records = [old, record("Casa", "Mall 1", id: "I1", day: 1), record("Lab", "Mall 1", id: "I2", day: 2)]

        XCTAssertEqual(AchievementProgressEvaluator.explorer(records: records).current, 2)
        XCTAssertEqual(GeoMapCityAggregate.distinctPlacesCount(in: records), 2)
        let viewer = ViewerCoffee(records: records)
        XCTAssertNotNil(viewer.places["I1"])
        XCTAssertNotNil(viewer.places["I2"])
    }
}
