import XCTest
@testable import Coffee

final class AddRecordMissingFieldsTests: XCTestCase {

    func test_nothingMissing_returnsNil() {
        XCTAssertNil(AddRecordMissingFields.firstIncomplete(invalid: []))
        XCTAssertNil(AddRecordMissingFields.hint(invalid: []))
    }

    func test_onlyPrice_namesPriceOnly() {
        let result = AddRecordMissingFields.firstIncomplete(invalid: [.priceAmount])
        XCTAssertEqual(result?.stepIndex, 0)
        XCTAssertEqual(result?.fields, [.priceAmount])
    }

    func test_firstStepWinsAndKeepsScreenOrder() {
        let result = AddRecordMissingFields.firstIncomplete(
            invalid: [.place, .priceAmount, .drinkType, .placeType]
        )
        XCTAssertEqual(result?.stepIndex, 0)
        XCTAssertEqual(result?.fields, [.drinkType, .priceAmount])
    }

    func test_laterStep_whenFirstComplete() {
        let result = AddRecordMissingFields.firstIncomplete(invalid: [.placeType, .place])
        XCTAssertEqual(result?.stepIndex, 1)
        XCTAssertEqual(result?.fields, [.place])
    }

    func test_hint_listsFieldsWithConjunction() throws {
        let hint = try XCTUnwrap(AddRecordMissingFields.hint(
            invalid: [.drinkType, .drinkSize, .priceAmount],
            locale: Locale(identifier: "en_US")
        ))
        XCTAssertEqual(hint, "Step 1: add the drink, the size, and the price.")
    }

    func test_hint_singleField() throws {
        let hint = try XCTUnwrap(AddRecordMissingFields.hint(
            invalid: [.priceAmount],
            locale: Locale(identifier: "en_US")
        ))
        XCTAssertEqual(hint, "Step 1: add the price.")
    }
}
