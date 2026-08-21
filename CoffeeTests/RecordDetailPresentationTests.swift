import XCTest
@testable import Coffee

final class RecordDetailPresentationTests: XCTestCase {

    private let catalogs = AppCatalogs.preview
    private let locale = Locale(identifier: "en_US_POSIX")
    private let timeZone = TimeZone(identifier: "UTC")!

    private func make(
        record: Record,
        customDrinkTypes: [UserDrinkType] = [],
        customDrinkSizes: [UserDrinkSize] = []
    ) -> RecordDetailPresentation {
        RecordDetailPresentation.make(
            record: record,
            catalogs: catalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            locale: locale,
            timeZone: timeZone
        )
    }

    // MARK: - Catalog resolution

    func test_resolvesSystemDrinkAndSize() {
        let presentation = make(
            record: .fixture(drinkTypeID: "americano", drinkSizeID: "ml250")
        )

        XCTAssertEqual(
            presentation.drinkName,
            catalogs.drinkType(id: "americano")?.displayName
        )
        XCTAssertEqual(
            presentation.sizeName,
            catalogs.drinkSize(id: "ml250")?.displayName
        )
    }

    func test_resolvesCustomDrinkAndSize() {
        let drinkID = UUID()
        let sizeID = UUID()
        let custom = UserDrinkType(
            id: drinkID,
            name: "Matcha latte",
            emoji: "🍵",
            createdAt: Date(timeIntervalSince1970: 0)
        )
        let customSize = UserDrinkSize(
            id: sizeID,
            volumeML: 375,
            createdAt: Date(timeIntervalSince1970: 0)
        )

        let presentation = make(
            record: .fixture(
                drinkTypeID: drinkID.uuidString,
                drinkSizeID: sizeID.uuidString
            ),
            customDrinkTypes: [custom],
            customDrinkSizes: [customSize]
        )

        XCTAssertEqual(presentation.drinkName, "Matcha latte")
        XCTAssertEqual(presentation.sizeName, customSize.displayName)
    }

    /// A record can outlive the custom drink it points at — the user
    /// deletes "Matcha latte" but last March's cups still reference it.
    /// The screen must stay readable instead of showing a raw UUID.
    func test_orphanedDrinkFallsBackToPlaceholder_andSizeDrops() {
        let presentation = make(
            record: .fixture(
                drinkTypeID: UUID().uuidString,
                drinkSizeID: UUID().uuidString
            )
        )

        XCTAssertEqual(
            presentation.drinkName,
            String(localized: "charts.records.row.unknownDrink", locale: locale)
        )
        XCTAssertNil(presentation.sizeName)
    }

    // MARK: - Price

    /// The detail screen is a receipt: it shows the currency actually
    /// paid, never a conversion into the user's base currency.
    func test_priceKeepsOriginalCurrency() {
        let presentation = make(
            record: .fixture(price: Money(amount: 420, currencyCode: "JPY"))
        )

        XCTAssertTrue(
            presentation.priceText.contains("420"),
            "Expected the original amount, got \(presentation.priceText)"
        )
    }

    // MARK: - Place

    func test_placeTitleUsesName_whenPresent() {
        let place = Location.Place(
            id: UUID(),
            name: "Pushkin Café",
            coordinates: Location.Coordinates(latitude: 55.75, longitude: 37.61),
            address: "26 Tverskoy Blvd, Moscow",
            cityName: "Moscow",
            countryCode: "RU",
            placeTypeID: "cafe"
        )

        let presentation = make(record: .fixture(place: place))

        XCTAssertEqual(presentation.placeTitle, "Pushkin Café")
        XCTAssertEqual(presentation.addressText, "26 Tverskoy Blvd, Moscow")
    }

    func test_placeTitleFallsBackToFirstAddressLine_whenUnnamed() {
        let place = Location.Place(
            id: UUID(),
            name: nil,
            coordinates: Location.Coordinates(latitude: 55.75, longitude: 37.61),
            address: "26 Tverskoy Blvd, Moscow, Russia",
            cityName: "Moscow",
            countryCode: "RU",
            placeTypeID: "cafe"
        )

        let presentation = make(record: .fixture(place: place))

        XCTAssertEqual(presentation.placeTitle, "26 Tverskoy Blvd")
    }

    // MARK: - Photos

    /// Anything that isn't an absolute http(s) address can never be
    /// loaded, and a kept entry would render as a carousel page stuck
    /// on its spinner forever.
    func test_photoURLsDropEntriesTheLoaderCannotResolve() {
        let presentation = make(
            record: .fixture(photoURLs: [
                "https://example.com/a.jpg",
                "not a url at all",
                "",
                "/users/u1/records/r1/photo_0.jpg",
                "file:///tmp/photo.jpg",
                "https://example.com/b.jpg",
            ])
        )

        XCTAssertEqual(
            presentation.photoURLs.map(\.absoluteString),
            ["https://example.com/a.jpg", "https://example.com/b.jpg"]
        )
    }

    func test_photoURLsEmptyForRecordWithoutPhotos() {
        XCTAssertTrue(make(record: .fixture()).photoURLs.isEmpty)
    }

    // MARK: - Edited footnote

    func test_freshRecordIsNotMarkedEdited() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let presentation = make(
            record: .fixture(createdAt: now, updatedAt: now)
        )

        XCTAssertNil(presentation.editedAtText)
    }

    /// Guards the case where a backend stamps the two timestamps from
    /// separate clock reads: a few hundred milliseconds apart is still
    /// the same write, not an edit.
    func test_subSecondTimestampDriftIsNotAnEdit() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let presentation = make(
            record: .fixture(
                createdAt: created,
                updatedAt: created.addingTimeInterval(0.4)
            )
        )

        XCTAssertNil(presentation.editedAtText)
    }

    func test_editedRecordCarriesFootnote() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let presentation = make(
            record: .fixture(
                createdAt: created,
                updatedAt: created.addingTimeInterval(3600)
            )
        )

        XCTAssertNotNil(presentation.editedAtText)
    }

    // MARK: - Optional fields

    func test_ratingAndNotesPassThrough() {
        let presentation = make(
            record: .fixture(rating: 4, notes: "  Best flat white in town  ")
        )

        XCTAssertEqual(presentation.rating, 4)
        XCTAssertEqual(presentation.notes, "Best flat white in town")
    }

    func test_skippedRatingAndNotesStayNil() {
        let presentation = make(record: .fixture(rating: nil, notes: nil))

        XCTAssertNil(presentation.rating)
        XCTAssertNil(presentation.notes)
    }
}
