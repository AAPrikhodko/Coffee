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

    func test_premium_limitIsProtectiveCapForEveryKind() {
        let service = PremiumEntitlementsService()
        for kind in CustomEntityKind.allCases {
            XCTAssertEqual(service.customEntityLimit(kind), kind.protectiveCap, "limit for \(kind)")
        }
    }

    func test_premium_allowsBelowCapAndBlocksAtCap() {
        let service = PremiumEntitlementsService()
        for kind in CustomEntityKind.allCases {
            let cap = kind.protectiveCap
            for count in [0, 3, cap - 1] {
                XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: count), .allowed)
            }
            XCTAssertEqual(
                service.canAddCustomEntity(kind, currentCount: cap),
                .blocked(.customLimitReached(kind: kind, limit: cap, current: cap))
            )
        }
    }

    func test_protectiveCaps() {
        XCTAssertEqual(CustomEntityKind.drinkType.protectiveCap, 30)
        XCTAssertEqual(CustomEntityKind.drinkSize.protectiveCap, 15)
        XCTAssertEqual(CustomEntityKind.placeType.protectiveCap, 15)
    }

    // MARK: - Photos (C36)

    func test_free_photoLimitIsOne() {
        XCTAssertEqual(FreeEntitlementsService().photoLimit(), 1)
    }

    func test_free_canAddPhoto_allowsBelowLimit() {
        XCTAssertEqual(FreeEntitlementsService().canAddPhoto(currentCount: 0), .allowed)
    }

    func test_free_canAddPhoto_blocksAtLimit() {
        let service = FreeEntitlementsService()
        XCTAssertEqual(
            service.canAddPhoto(currentCount: 1),
            .blocked(.photoLimitReached(limit: 1, current: 1))
        )
    }

    func test_premium_photoLimitIsMaxPhotoCount() {
        XCTAssertEqual(
            PremiumEntitlementsService().photoLimit(),
            Record.maxPhotoCount
        )
    }

    func test_premium_canAddPhoto_allowsBelowLimit() {
        let service = PremiumEntitlementsService()
        for count in 0..<Record.maxPhotoCount {
            XCTAssertEqual(service.canAddPhoto(currentCount: count), .allowed, "count \(count)")
        }
    }

    func test_premium_canAddPhoto_blocksAtMax() {
        let service = PremiumEntitlementsService()
        XCTAssertEqual(
            service.canAddPhoto(currentCount: Record.maxPhotoCount),
            .blocked(.photoLimitReached(limit: Record.maxPhotoCount, current: Record.maxPhotoCount))
        )
    }

    // MARK: - PDF export (C51a)

    func test_free_canExportPDF_isBlockedAsPremiumGate() {
        // Phase-plan D11: PDF report is Premium-only. Free must
        // emit the dedicated `.pdfExportRequiresPremium` reason so
        // the records sheet share menu can route to the paywall
        // with the right context copy.
        XCTAssertEqual(
            FreeEntitlementsService().canExportPDF(),
            .blocked(.pdfExportRequiresPremium)
        )
    }

    func test_premium_canExportPDF_isAllowed() {
        XCTAssertEqual(PremiumEntitlementsService().canExportPDF(), .allowed)
    }

    // MARK: - Upgrade offer

    func test_onlyFreeOffersUpgrade() {
        XCTAssertTrue(FreeEntitlementsService().offersUpgrade)
        XCTAssertFalse(PremiumEntitlementsService().offersUpgrade)
        XCTAssertFalse(LaunchEntitlementsService().offersUpgrade)
    }

    // MARK: - Launch (1.0)

    func test_launch_isNotPremium() {
        XCTAssertFalse(LaunchEntitlementsService().isPremium)
    }

    func test_launch_customEntitiesCappedByProtectiveCap() {
        let service = LaunchEntitlementsService()
        for kind in CustomEntityKind.allCases {
            let cap = kind.protectiveCap
            XCTAssertEqual(service.customEntityLimit(kind), cap, "limit for \(kind)")
            XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: 3), .allowed)
            XCTAssertEqual(service.canAddCustomEntity(kind, currentCount: cap - 1), .allowed)
            XCTAssertEqual(
                service.canAddCustomEntity(kind, currentCount: cap),
                .blocked(.customLimitReached(kind: kind, limit: cap, current: cap))
            )
        }
    }

    func test_launch_photoLimitMatchesFree() {
        let service = LaunchEntitlementsService()
        XCTAssertEqual(service.photoLimit(), FreeEntitlementsService.photoLimit)
        XCTAssertEqual(service.canAddPhoto(currentCount: 0), .allowed)
        XCTAssertEqual(
            service.canAddPhoto(currentCount: 1),
            .blocked(.photoLimitReached(limit: 1, current: 1))
        )
    }

    func test_launch_canExportPDF_isAllowed() {
        XCTAssertEqual(LaunchEntitlementsService().canExportPDF(), .allowed)
    }
}
