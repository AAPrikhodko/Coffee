import XCTest
@testable import Coffee

final class AddRecordDraftTests: XCTestCase {

    // MARK: - Helpers

    /// Anchor "now" at 2026-04-26T12:00:00Z so date validation has a
    /// stable reference point regardless of the test host's clock.
    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private func validDraft() -> AddRecordDraft {
        AddRecordDraft(
            drinkTypeID: "americano",
            drinkSizeID: "ml250",
            priceAmountText: "3.50",
            currencyCode: "USD",
            date: Self.now.addingTimeInterval(-3600),
            placeTypeID: "cafe",
            place: .fixture
        )
    }

    // MARK: - Init / normalisation

    func test_init_uppercasesCurrencyCode() {
        let draft = AddRecordDraft(currencyCode: "eur")
        XCTAssertEqual(draft.currencyCode, "EUR")
    }

    func test_init_defaultsAreEmpty() {
        let draft = AddRecordDraft()
        XCTAssertNil(draft.drinkTypeID)
        XCTAssertNil(draft.drinkSizeID)
        XCTAssertNil(draft.placeTypeID)
        XCTAssertNil(draft.place)
        XCTAssertEqual(draft.priceAmountText, "")
        XCTAssertEqual(draft.currencyCode, "")
        XCTAssertEqual(draft.notes, "")
        XCTAssertNil(draft.rating)
    }

    // MARK: - Price parsing

    func test_parsedPriceAmount_acceptsDotSeparator() {
        var draft = AddRecordDraft()
        draft.priceAmountText = "3.45"
        XCTAssertEqual(draft.parsedPriceAmount, Decimal(string: "3.45"))
    }

    func test_parsedPriceAmount_acceptsCommaSeparator() {
        var draft = AddRecordDraft()
        draft.priceAmountText = "3,45"
        // Either the current locale parses it, or the dot-normalisation
        // fallback does — both produce 3.45.
        XCTAssertEqual(draft.parsedPriceAmount, Decimal(string: "3.45"))
    }

    func test_parsedPriceAmount_returnsNilForEmpty() {
        var draft = AddRecordDraft()
        draft.priceAmountText = ""
        XCTAssertNil(draft.parsedPriceAmount)
    }

    func test_parsedPriceAmount_returnsNilForGarbage() {
        var draft = AddRecordDraft()
        draft.priceAmountText = "abc"
        XCTAssertNil(draft.parsedPriceAmount)
    }

    func test_parsedPriceAmount_stripsSpaces() {
        var draft = AddRecordDraft()
        draft.priceAmountText = "1 234.56"
        XCTAssertEqual(draft.parsedPriceAmount, Decimal(string: "1234.56"))
    }

    // MARK: - Validation

    func test_invalidFields_emptyDraftFlagsEverythingButDate() {
        let draft = AddRecordDraft()
        let invalid = draft.invalidFields(now: Self.now)
        XCTAssertTrue(invalid.contains(.drinkType))
        XCTAssertTrue(invalid.contains(.drinkSize))
        XCTAssertTrue(invalid.contains(.priceAmount))
        XCTAssertTrue(invalid.contains(.currency))
        XCTAssertTrue(invalid.contains(.placeType))
        XCTAssertTrue(invalid.contains(.place))
    }

    func test_invalidFields_validDraftIsEmpty() {
        let draft = validDraft()
        XCTAssertTrue(draft.invalidFields(now: Self.now).isEmpty)
        XCTAssertTrue(draft.isValid(now: Self.now))
    }

    func test_invalidFields_flagsZeroPrice() {
        var draft = validDraft()
        draft.priceAmountText = "0"
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.priceAmount))
    }

    func test_invalidFields_flagsNegativePrice() {
        var draft = validDraft()
        draft.priceAmountText = "-5"
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.priceAmount))
    }

    func test_invalidFields_flagsFutureDate() {
        var draft = validDraft()
        draft.date = Self.now.addingTimeInterval(86_400)
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.date))
    }

    func test_invalidFields_flagsTwoLetterCurrency() {
        var draft = validDraft()
        draft.currencyCode = "US"
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.currency))
    }

    func test_invalidFields_flagsMissingPlace() {
        var draft = validDraft()
        draft.place = nil
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.place))
        XCTAssertFalse(draft.isValid(now: Self.now))
    }

    func test_invalidFields_flagsDateBeforeRegisteredAt() {
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3600 / 2)   // 30 min before now
        draft.date = Self.now.addingTimeInterval(-3600)             // 60 min before now
        let invalid = draft.invalidFields(now: Self.now, registeredAt: registeredAt)
        XCTAssertTrue(invalid.contains(.date))
        XCTAssertFalse(draft.isValid(now: Self.now, registeredAt: registeredAt))
    }

    func test_invalidFields_acceptsDateExactlyAtRegisteredAt() {
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3600)
        draft.date = registeredAt
        XCTAssertFalse(draft.invalidFields(now: Self.now, registeredAt: registeredAt).contains(.date))
        XCTAssertTrue(draft.isValid(now: Self.now, registeredAt: registeredAt))
    }

    func test_invalidFields_nilRegisteredAt_skipsLowerBound() {
        var draft = validDraft()
        draft.date = Self.now.addingTimeInterval(-3600 * 24 * 365 * 10) // 10 years ago
        // No registeredAt → no min-bound check (legacy/test behaviour).
        XCTAssertFalse(draft.invalidFields(now: Self.now).contains(.date))
        XCTAssertTrue(draft.isValid(now: Self.now))
    }

    // MARK: - Build

    func test_build_returnsNilWhenInvalid() {
        let draft = AddRecordDraft()
        XCTAssertNil(draft.build(userID: "u1", now: Self.now))
    }

    func test_build_returnsRecordWhenValid() {
        let draft = validDraft()
        let record = draft.build(userID: "u1", now: Self.now)
        XCTAssertNotNil(record)
        XCTAssertEqual(record?.userID, "u1")
        XCTAssertEqual(record?.drinkTypeID, "americano")
        XCTAssertEqual(record?.drinkSizeID, "ml250")
        XCTAssertEqual(record?.price.amount, Decimal(string: "3.50"))
        XCTAssertEqual(record?.price.currencyCode, "USD")
        XCTAssertEqual(record?.createdAt, Self.now)
        XCTAssertEqual(record?.updatedAt, Self.now)
    }

    func test_build_stampsPlaceTypeOntoPlace() {
        // The form picker overrides the place's own placeTypeID — the
        // user's explicit pick beats whatever the map flow stamped.
        var draft = validDraft()
        draft.placeTypeID = "restaurant"
        let record = draft.build(userID: "u1", now: Self.now)
        XCTAssertEqual(record?.place.placeTypeID, "restaurant")
        XCTAssertEqual(record?.place.coordinates, Location.Place.fixture.coordinates)
        XCTAssertEqual(record?.place.address, Location.Place.fixture.address)
    }

    func test_build_normalisesNotes() {
        var draft = validDraft()
        draft.notes = "  Tasty!  "
        let record = draft.build(userID: "u1", now: Self.now)
        XCTAssertEqual(record?.notes, "Tasty!")
    }

    func test_build_emptyNotesBecomesNil() {
        var draft = validDraft()
        draft.notes = "    \n  "
        let record = draft.build(userID: "u1", now: Self.now)
        XCTAssertNil(record?.notes)
    }

    func test_build_truncatesOverlongNotes() {
        var draft = validDraft()
        let oversized = String(repeating: "a", count: AddRecordDraft.maxNotesLength + 50)
        draft.notes = oversized
        let record = draft.build(userID: "u1", now: Self.now)
        XCTAssertEqual(record?.notes?.count, AddRecordDraft.maxNotesLength)
    }

    func test_build_returnsNilWhenDateBeforeRegisteredAt() {
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3600 / 2)
        draft.date = Self.now.addingTimeInterval(-3600)
        XCTAssertNil(draft.build(userID: "u1", now: Self.now, registeredAt: registeredAt))
    }

    func test_build_succeedsWhenDateAtOrAfterRegisteredAt() {
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3600)
        draft.date = Self.now.addingTimeInterval(-1800) // 30 min before now, after registeredAt
        let record = draft.build(userID: "u1", now: Self.now, registeredAt: registeredAt)
        XCTAssertNotNil(record)
    }
}
