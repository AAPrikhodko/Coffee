import XCTest
@testable import Coffee

final class AnalyticsConsentStoreTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "analytics.consent.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - UserDefaults

    func test_startsUnanswered() {
        let store = UserDefaultsAnalyticsConsentStore(defaults: defaults)
        XCTAssertNil(store.decision)
    }

    func test_roundTripsBothAnswers() {
        let store = UserDefaultsAnalyticsConsentStore(defaults: defaults)

        store.record(.granted)
        XCTAssertEqual(store.decision, .granted)

        store.record(.denied)
        XCTAssertEqual(store.decision, .denied)
    }

    func test_survivesANewInstanceOverTheSameDefaults() {
        UserDefaultsAnalyticsConsentStore(defaults: defaults).record(.denied)
        XCTAssertEqual(
            UserDefaultsAnalyticsConsentStore(defaults: defaults).decision,
            .denied
        )
    }

    func test_resetReturnsToUnanswered() {
        let store = UserDefaultsAnalyticsConsentStore(defaults: defaults)
        store.record(.granted)
        store.reset()
        XCTAssertNil(store.decision)
    }

    /// A value written by some future version we cannot parse must read
    /// as "unanswered" rather than crash or silently mean `.granted`.
    func test_unrecognisedStoredValueReadsAsUnanswered() {
        defaults.set("maybe", forKey: "analytics.consent.v1")
        XCTAssertNil(UserDefaultsAnalyticsConsentStore(defaults: defaults).decision)
    }

    // MARK: - In-memory twin

    func test_inMemoryStoreMatchesTheContract() {
        let store = InMemoryAnalyticsConsentStore()
        XCTAssertNil(store.decision)

        store.record(.granted)
        XCTAssertEqual(store.decision, .granted)

        store.reset()
        XCTAssertNil(store.decision)
    }

    func test_inMemoryStoreCanStartAnswered() {
        XCTAssertEqual(
            InMemoryAnalyticsConsentStore(decision: .denied).decision,
            .denied
        )
    }
}
