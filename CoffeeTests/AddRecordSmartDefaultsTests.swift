import XCTest
@testable import Coffee

/// Unit tests for `AddRecordSmartDefaults` (C95).
///
/// The helper is pure-core, so tests cover three scenarios:
///
/// 1. Last-record memory wins on empty fields.
/// 2. Caller-provided fields on `base` win over memory.
/// 3. Fallback kicks in when there is no last record.
final class AddRecordSmartDefaultsTests: XCTestCase {

    // MARK: - Fixtures

    private static let fixedNow = Date(timeIntervalSince1970: 1_777_550_400)

    private func recordFixture(
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        placeTypeID: String = "cafe"
    ) -> Record {
        let place = Location.Place(
            name: "Test cafe",
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "Test address",
            placeTypeID: placeTypeID
        )
        return Record(
            userID: "user-1",
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: Decimal(3), currencyCode: "USD"),
            date: Self.fixedNow,
            place: place,
            createdAt: Self.fixedNow,
            updatedAt: Self.fixedNow
        )
    }

    // MARK: - Last-record memory

    func test_seeded_usesLastRecord_whenDraftIsEmpty() {
        let last = recordFixture(
            drinkTypeID: "latte",
            drinkSizeID: "ml300",
            placeTypeID: "office"
        )
        let seeded = AddRecordSmartDefaults.seeded(
            base: AddRecordDraft(),
            lastRecord: last,
            fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
        )
        XCTAssertEqual(seeded.drinkTypeID, "latte")
        XCTAssertEqual(seeded.drinkSizeID, "ml300")
        XCTAssertEqual(seeded.placeTypeID, "office")
    }

    func test_seeded_doesNotOverwrite_callerPreFilledFields() {
        let last = recordFixture(
            drinkTypeID: "latte",
            drinkSizeID: "ml300",
            placeTypeID: "office"
        )
        let base = AddRecordDraft(
            drinkTypeID: "espresso",
            drinkSizeID: "ml50",
            placeTypeID: "home"
        )
        let seeded = AddRecordSmartDefaults.seeded(
            base: base,
            lastRecord: last,
            fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
        )
        XCTAssertEqual(seeded.drinkTypeID, "espresso", "base wins over last-record")
        XCTAssertEqual(seeded.drinkSizeID, "ml50")
        XCTAssertEqual(seeded.placeTypeID, "home")
    }

    func test_seeded_preservesUnrelatedFields() {
        let last = recordFixture()
        let base = AddRecordDraft(
            priceAmountText: "5.50",
            currencyCode: "EUR",
            date: Self.fixedNow.addingTimeInterval(-3600),
            notes: "morning brew"
        )
        let seeded = AddRecordSmartDefaults.seeded(
            base: base,
            lastRecord: last,
            fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
        )
        XCTAssertEqual(seeded.priceAmountText, "5.50")
        XCTAssertEqual(seeded.currencyCode, "EUR")
        XCTAssertEqual(seeded.notes, "morning brew")
        // And memory still seeded the empty drink/size fields:
        XCTAssertEqual(seeded.drinkTypeID, "americano")
        XCTAssertEqual(seeded.drinkSizeID, "ml250")
    }

    // MARK: - Fallback

    func test_seeded_fallsBackToFallbackPlaceTypeID_whenNoLastRecord() {
        let seeded = AddRecordSmartDefaults.seeded(
            base: AddRecordDraft(),
            lastRecord: nil,
            fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
        )
        XCTAssertNil(seeded.drinkTypeID, "no last record, no draft override")
        XCTAssertNil(seeded.drinkSizeID)
        XCTAssertEqual(seeded.placeTypeID, "cafe")
    }

    func test_seeded_emptyStringDraftFields_treatedAsUnset() {
        let last = recordFixture(drinkTypeID: "mocha", drinkSizeID: "ml150")
        let base = AddRecordDraft(drinkTypeID: "", drinkSizeID: "")
        let seeded = AddRecordSmartDefaults.seeded(
            base: base,
            lastRecord: last,
            fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
        )
        XCTAssertEqual(seeded.drinkTypeID, "mocha")
        XCTAssertEqual(seeded.drinkSizeID, "ml150")
    }
}
