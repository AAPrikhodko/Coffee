import XCTest
@testable import Coffee

final class CustomCatalogCounterTests: XCTestCase {

    // MARK: - With upgrade (Free)

    func test_upgrade_visibleFromFirstItem() {
        XCTAssertFalse(CustomCatalogCounter.isVisible(count: 0, limit: 3, offersUpgrade: true))
        XCTAssertTrue(CustomCatalogCounter.isVisible(count: 1, limit: 3, offersUpgrade: true))
    }

    func test_upgrade_locksAtLimit() {
        XCTAssertFalse(CustomCatalogCounter.isLocked(count: 2, limit: 3, offersUpgrade: true))
        XCTAssertTrue(CustomCatalogCounter.isLocked(count: 3, limit: 3, offersUpgrade: true))
    }

    func test_upgrade_neverAtProtectiveCap() {
        XCTAssertFalse(CustomCatalogCounter.isAtProtectiveCap(count: 3, limit: 3, offersUpgrade: true))
    }

    // MARK: - Without upgrade (launch, Premium)

    func test_noUpgrade_visibleOnlyInLastWindow() {
        XCTAssertFalse(CustomCatalogCounter.isVisible(count: 24, limit: 30, offersUpgrade: false))
        XCTAssertTrue(CustomCatalogCounter.isVisible(count: 25, limit: 30, offersUpgrade: false))
        XCTAssertTrue(CustomCatalogCounter.isVisible(count: 30, limit: 30, offersUpgrade: false))
    }

    func test_noUpgrade_smallLimitStillHidesAtZero() {
        XCTAssertFalse(CustomCatalogCounter.isVisible(count: 0, limit: 3, offersUpgrade: false))
        XCTAssertTrue(CustomCatalogCounter.isVisible(count: 1, limit: 3, offersUpgrade: false))
    }

    func test_noUpgrade_neverLocked() {
        XCTAssertFalse(CustomCatalogCounter.isLocked(count: 30, limit: 30, offersUpgrade: false))
    }

    func test_noUpgrade_atProtectiveCap() {
        XCTAssertFalse(CustomCatalogCounter.isAtProtectiveCap(count: 29, limit: 30, offersUpgrade: false))
        XCTAssertTrue(CustomCatalogCounter.isAtProtectiveCap(count: 30, limit: 30, offersUpgrade: false))
    }

    // MARK: - Unlimited

    func test_nilLimit_hidesEverything() {
        XCTAssertFalse(CustomCatalogCounter.isVisible(count: 5, limit: nil, offersUpgrade: true))
        XCTAssertFalse(CustomCatalogCounter.isLocked(count: 5, limit: nil, offersUpgrade: true))
        XCTAssertFalse(CustomCatalogCounter.isAtProtectiveCap(count: 5, limit: nil, offersUpgrade: false))
    }
}
