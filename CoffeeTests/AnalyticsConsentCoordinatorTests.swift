import XCTest
@testable import Coffee

@MainActor
final class AnalyticsConsentCoordinatorTests: XCTestCase {

    private func makeCoordinator(
        decision: AnalyticsConsent? = nil,
        regionCode: String?
    ) -> (AnalyticsConsentCoordinator, AnalyticsServiceMock) {
        let service = AnalyticsServiceMock()
        let coordinator = AnalyticsConsentCoordinator(
            store: InMemoryAnalyticsConsentStore(decision: decision),
            service: service,
            regionCode: regionCode
        )
        return (coordinator, service)
    }

    // MARK: - Launch

    /// The whole point of the gate: a first launch in Germany must not
    /// switch the vendor on.
    func test_applyStoredDecision_leavesCollectionOffForUnaskedEEAUser() {
        let (coordinator, service) = makeCoordinator(regionCode: "DE")
        coordinator.applyStoredDecision()
        XCTAssertEqual(service.collectionCalls, [false])
    }

    func test_applyStoredDecision_enablesCollectionForUnaskedUserElsewhere() {
        let (coordinator, service) = makeCoordinator(regionCode: "US")
        coordinator.applyStoredDecision()
        XCTAssertEqual(service.collectionCalls, [true])
    }

    /// Firebase remembers its own flag across launches; we overwrite it
    /// every time so a stale SDK state can never outvote the store.
    func test_applyStoredDecision_reassertsARefusalOnEveryLaunch() {
        let (coordinator, service) = makeCoordinator(decision: .denied, regionCode: "US")
        coordinator.applyStoredDecision()
        coordinator.applyStoredDecision()
        XCTAssertEqual(service.collectionCalls, [false, false])
    }

    func test_applyStoredDecision_honoursAStoredYesInTheEEA() {
        let (coordinator, service) = makeCoordinator(decision: .granted, regionCode: "FR")
        coordinator.applyStoredDecision()
        XCTAssertEqual(service.collectionCalls, [true])
    }

    // MARK: - Prompting

    func test_needsPrompt_onlyForAnUnaskedUserWhereConsentIsRequired() {
        XCTAssertTrue(makeCoordinator(regionCode: "IE").0.needsPrompt)
        XCTAssertFalse(makeCoordinator(regionCode: "US").0.needsPrompt)
        XCTAssertFalse(makeCoordinator(decision: .denied, regionCode: "IE").0.needsPrompt)
        XCTAssertFalse(makeCoordinator(decision: .granted, regionCode: "IE").0.needsPrompt)
    }

    func test_recording_clearsTheNeedToPrompt() {
        let (coordinator, _) = makeCoordinator(regionCode: "DE")
        XCTAssertTrue(coordinator.needsPrompt)
        coordinator.record(.denied)
        XCTAssertFalse(coordinator.needsPrompt)
    }

    // MARK: - Recording

    func test_record_appliesToTheVendorImmediately() {
        let (coordinator, service) = makeCoordinator(regionCode: "DE")
        coordinator.record(.granted)
        XCTAssertEqual(service.collectionCalls, [true])
        XCTAssertEqual(coordinator.decision, .granted)
    }

    /// A refusal has to survive the process, otherwise the next launch
    /// silently re-enables collection for a user who said no.
    func test_record_persistsThroughTheStore() {
        let store = InMemoryAnalyticsConsentStore()
        let first = AnalyticsConsentCoordinator(
            store: store, service: AnalyticsServiceMock(), regionCode: "US"
        )
        first.record(.denied)

        let service = AnalyticsServiceMock()
        let relaunched = AnalyticsConsentCoordinator(
            store: store, service: service, regionCode: "US"
        )
        relaunched.applyStoredDecision()

        XCTAssertEqual(relaunched.decision, .denied)
        XCTAssertEqual(service.collectionCalls, [false])
    }

    // MARK: - Settings toggle

    func test_isCollectionEnabled_setterRecordsADecision() {
        let (coordinator, service) = makeCoordinator(regionCode: "US")

        coordinator.isCollectionEnabled = false
        XCTAssertEqual(coordinator.decision, .denied)
        XCTAssertFalse(coordinator.isCollectionEnabled)

        coordinator.isCollectionEnabled = true
        XCTAssertEqual(coordinator.decision, .granted)
        XCTAssertTrue(coordinator.isCollectionEnabled)

        XCTAssertEqual(service.collectionCalls, [false, true])
    }

    /// The toggle must show the truth before it is ever touched: off in
    /// the EEA, on elsewhere.
    func test_isCollectionEnabled_reflectsTheRegionBeforeAnyAnswer() {
        XCTAssertFalse(makeCoordinator(regionCode: "DE").0.isCollectionEnabled)
        XCTAssertTrue(makeCoordinator(regionCode: "US").0.isCollectionEnabled)
    }
}
