import XCTest
@testable import Coffee

/// Behavioural tests for the two stateless `EntitlementsService`
/// implementations. Both are deterministic value types — there's no
/// async or IO to coordinate, so we assert results directly.
final class EntitlementsServiceTests: XCTestCase {

    // MARK: - Free

    func test_free_isNotPremium() {
        XCTAssertFalse(FreeEntitlementsService().isPremium)
    }

    func test_free_limitIsThreeForEveryKind() {
        let service = FreeEntitlementsService()
        for kind in CustomEntityKind.allCases {
            XCTAssertEqual(service.customEntityLimit(kind), 3, "limit for \(kind)")
        }
    }

    func test_free_allowsBelowLimit() {
        let service = FreeEntitlementsService()
        for kind in CustomEntityKind.allCases {
            XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: 0), .allowed)
            XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: 1), .allowed)
            XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: 2), .allowed)
        }
    }

    func test_free_blocksAtLimit() {
        let service = FreeEntitlementsService()
        let result = service.canAddCustomEntity(.drinkType, currentCount: 3)

        XCTAssertEqual(
            result,
            .blocked(.customLimitReached(kind: .drinkType, limit: 3, current: 3))
        )
    }

    func test_free_blocksAboveLimit() {
        // Defensive: a stale UI could call us with `currentCount > limit`
        // on a stale read. We must still block — never allow adding
        // a 5th entity just because we saw 4.
        let service = FreeEntitlementsService()
        let result = service.canAddCustomEntity(.placeType, currentCount: 7)

        XCTAssertEqual(
            result,
            .blocked(.customLimitReached(kind: .placeType, limit: 3, current: 7))
        )
    }

    func test_free_carriesKindThroughBlock() {
        // The paywall sheet renders its contextual hint off the
        // `kind` payload — make sure the service doesn't lose it
        // between input and `.blocked` output.
        let service = FreeEntitlementsService()
        for kind in CustomEntityKind.allCases {
            let result = service.canAddCustomEntity(kind, currentCount: 3)
            guard case .blocked(.customLimitReached(let payloadKind, _, _)) = result else {
                return XCTFail("Expected blocked for \(kind)")
            }
            XCTAssertEqual(payloadKind, kind)
        }
    }

    // MARK: - Premium

    func test_premium_isPremium() {
        XCTAssertTrue(PremiumEntitlementsService().isPremium)
    }

    func test_premium_limitIsNilForEveryKind() {
        let service = PremiumEntitlementsService()
        for kind in CustomEntityKind.allCases {
            XCTAssertNil(service.customEntityLimit(kind), "Premium must be unlimited for \(kind)")
        }
    }

    func test_premium_alwaysAllows() {
        let service = PremiumEntitlementsService()
        // Sample a few absurdly high counts so a future regression
        // (e.g. accidental overflow / off-by-one) shows up regardless
        // of the underlying limit constant.
        for count in [0, 1, 3, 100, Int.max - 1] {
            for kind in CustomEntityKind.allCases {
                XCTAssertEqual(
                    service.canAddCustomEntity(kind, currentCount: count),
                    .allowed,
                    "Premium must allow \(kind) at count \(count)"
                )
            }
        }
    }
}
