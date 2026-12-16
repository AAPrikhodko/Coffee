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
        // Registration: today minus ~3 days (still mid-afternoon).
        // Picked date: same time, ~10 days ago. Strictly before
        // registration day, must be flagged.
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3 * 86_400)
        draft.date = Self.now.addingTimeInterval(-10 * 86_400)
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

    /// C100a.2: regression coverage for the Calendar tab "+ Add coffee"
    /// flow when the user registered earlier today. `selectedDay` is
    /// normalised to `Calendar.startOfDay(for:)` (midnight) and would
    /// previously read as `< registeredAt` (today's afternoon),
    /// flipping the step-2 indicator into "incomplete" state. The
    /// validation is now day-level so same-calendar-day picks
    /// always pass.
    func test_invalidFields_acceptsTodayMidnight_whenRegisteredAtThisMorning() {
        var draft = validDraft()
        let calendar = Calendar.current
        let todayMidnight = calendar.startOfDay(for: Self.now)
        let registeredAt = todayMidnight.addingTimeInterval(9 * 3600)   // today 09:00
        draft.date = todayMidnight                                     // today 00:00
        XCTAssertFalse(
            draft.invalidFields(now: Self.now, registeredAt: registeredAt).contains(.date),
            "Same-day midnight pick must be valid even if registration was later in the day."
        )
        XCTAssertTrue(draft.isValid(now: Self.now, registeredAt: registeredAt))
    }

    func test_invalidFields_acceptsYesterdayMidnight_whenRegisteredYesterdayAfternoon() {
        var draft = validDraft()
        let calendar = Calendar.current
        let todayMidnight = calendar.startOfDay(for: Self.now)
        let yesterdayMidnight = todayMidnight.addingTimeInterval(-86_400)
        let registeredAt = yesterdayMidnight.addingTimeInterval(15 * 3600) // yesterday 15:00
        draft.date = yesterdayMidnight                                     // yesterday 00:00
        XCTAssertFalse(
            draft.invalidFields(now: Self.now, registeredAt: registeredAt).contains(.date),
            "Same-day pick is valid regardless of timestamp ordering inside the day."
        )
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
        // C100a.2: validation now compares calendar days, so the
        // bad-date case has to live on a strictly earlier day,
        // not just a sub-day timestamp gap.
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3 * 86_400)
        draft.date = Self.now.addingTimeInterval(-10 * 86_400)
        XCTAssertNil(draft.build(userID: "u1", now: Self.now, registeredAt: registeredAt))
    }

    func test_build_succeedsWhenDateAtOrAfterRegisteredAt() {
        var draft = validDraft()
        let registeredAt = Self.now.addingTimeInterval(-3600)
        draft.date = Self.now.addingTimeInterval(-1800) // 30 min before now, after registeredAt
        let record = draft.build(userID: "u1", now: Self.now, registeredAt: registeredAt)
        XCTAssertNotNil(record)
    }

    // MARK: - prefillDate (C106)

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func utcDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func test_prefillDate_pastDay_takesCurrentTimeOfDay() {
        let result = AddRecordDraft.prefillDate(
            day: Self.utcDate(2026, 11, 20),
            now: Self.utcDate(2026, 11, 25, 14, 37),
            calendar: Self.utc
        )
        XCTAssertEqual(result, Self.utcDate(2026, 11, 20, 14, 37))
    }

    func test_prefillDate_today_neverLandsInTheFuture() {
        let now = Self.utcDate(2026, 11, 25, 14, 37).addingTimeInterval(20)
        let result = AddRecordDraft.prefillDate(
            day: Self.utcDate(2026, 11, 25),
            now: now,
            calendar: Self.utc
        )
        XCTAssertLessThanOrEqual(result, now)
        XCTAssertEqual(result, Self.utcDate(2026, 11, 25, 14, 37))
    }

    // MARK: - Free coffee (C108)

    func test_free_isValidWithoutAnAmount() {
        var draft = validDraft()
        draft.priceAmountText = ""
        draft.isFree = true
        XCTAssertFalse(draft.invalidFields(now: Self.now).contains(.priceAmount))
    }

    func test_free_buildsZeroAmountAndIgnoresTypedText() throws {
        var draft = validDraft()
        draft.isFree = true
        let record = try XCTUnwrap(draft.build(userID: "u1", now: Self.now))
        XCTAssertEqual(record.price.amount, 0)
        XCTAssertEqual(draft.priceAmountText, "3.50", "typed amount survives for when free is switched off")
    }

    func test_emptyAndNotFree_isInvalid() {
        var draft = validDraft()
        draft.priceAmountText = ""
        XCTAssertTrue(draft.invalidFields(now: Self.now).contains(.priceAmount))
    }

    func test_editingFreeRecord_opensAsFree() {
        let record = Record.fixture(price: Money(amount: 0, currencyCode: "EUR"))
        let draft = AddRecordDraft(editing: record)
        XCTAssertTrue(draft.isFree)
        XCTAssertEqual(draft.priceAmountText, "")
    }

    func test_editingPaidRecord_opensAsPaid() {
        let draft = AddRecordDraft(editing: Record.fixture())
        XCTAssertFalse(draft.isFree)
    }

    func test_freeDefault_homeSwitchesOnAndLeavingUndoesIt() {
        var draft = validDraft()
        draft.priceAmountText = ""
        draft.placeTypeID = AddRecordDraft.homePlaceTypeID
        draft.applyFreeDefault(userChosePrice: false)
        XCTAssertTrue(draft.isFree)
        XCTAssertTrue(draft.isFreeSetAutomatically)

        draft.placeTypeID = "cafe"
        draft.applyFreeDefault(userChosePrice: false)
        XCTAssertFalse(draft.isFree)
    }

    /// 2026-12-16: coffee at home stays out of the feed by default.
    func test_shareDefault_homeKeepsOutOfFeed_untilLeft() {
        var draft = validDraft()
        draft.placeTypeID = AddRecordDraft.homePlaceTypeID
        draft.applyShareDefault(userChoseSharing: false)
        XCTAssertFalse(draft.sharesToFeed)

        draft.placeTypeID = "cafe"
        draft.applyShareDefault(userChoseSharing: false)
        XCTAssertTrue(draft.sharesToFeed)
    }

    func test_shareDefault_respectsUserChoice() {
        var draft = validDraft()
        draft.placeTypeID = AddRecordDraft.homePlaceTypeID
        draft.applyShareDefault(userChoseSharing: true)
        XCTAssertTrue(draft.sharesToFeed)
    }

    func test_shareChoice_isBuiltIntoTheRecord_andSeededOnEdit() throws {
        var draft = validDraft()
        draft.sharesToFeed = false
        let record = try XCTUnwrap(draft.build(userID: "u1", now: Self.now))
        XCTAssertFalse(record.sharesToFeed)
        XCTAssertFalse(AddRecordDraft(editing: record).sharesToFeed)
        XCTAssertFalse(record.replacingPhotos(["https://example.com/a.jpg"]).sharesToFeed)
    }

    func test_freeDefault_respectsUserChoice() {
        var draft = validDraft()
        draft.placeTypeID = AddRecordDraft.homePlaceTypeID
        draft.applyFreeDefault(userChosePrice: true)
        XCTAssertFalse(draft.isFree)
    }

    func test_freeDefault_doesNotUndoManualFree() {
        var draft = validDraft()
        draft.isFree = true
        draft.placeTypeID = "cafe"
        draft.applyFreeDefault(userChosePrice: false)
        XCTAssertTrue(draft.isFree, "only an automatic free is undone")
    }
}
