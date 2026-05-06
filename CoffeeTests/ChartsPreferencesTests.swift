import XCTest
@testable import Coffee

final class ChartsPreferencesTests: XCTestCase {

    // MARK: - State Codable round-trip

    func test_state_codableRoundTrip_preservesAllFields() throws {
        let state = ChartsPreferenceState(
            period: .thisYear,
            measure: .liters,
            groupBy: .country,
            chartType: .bar,
            activeFilters: [
                ChartsFilter(kind: .drinkType, value: "americano"),
                ChartsFilter(kind: .country, value: "us")
            ]
        )

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ChartsPreferenceState.self, from: data)

        XCTAssertEqual(decoded, state)
        // Country filter values are uppercased on construction.
        XCTAssertEqual(decoded.activeFilters[1].value, "US")
    }

    func test_state_codableRoundTrip_emptyState() throws {
        let data = try JSONEncoder().encode(ChartsPreferenceState.empty)
        let decoded = try JSONDecoder().decode(ChartsPreferenceState.self, from: data)
        XCTAssertEqual(decoded, .empty)
    }

    func test_state_codableRoundTrip_customPeriod() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = Date(timeIntervalSince1970: 1_710_000_000)
        let state = ChartsPreferenceState(period: .custom(start: start, end: end))

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ChartsPreferenceState.self, from: data)

        guard case let .custom(decodedStart, decodedEnd) = decoded.period else {
            return XCTFail("Decoded period was not .custom")
        }
        XCTAssertEqual(decodedStart, start)
        XCTAssertEqual(decodedEnd, end)
    }

    // MARK: - InMemoryChartsPreferences

    func test_inMemory_savesAndLoadsFullState() {
        let store = InMemoryChartsPreferences()
        XCTAssertEqual(store.loadAll(), .empty)

        let state = ChartsPreferenceState(
            period: .thisWeek,
            measure: .cups,
            groupBy: .drinkType,
            chartType: .donut,
            activeFilters: [ChartsFilter(kind: .drinkType, value: "latte")]
        )
        store.save(state)
        XCTAssertEqual(store.loadAll(), state)
    }

    func test_inMemory_initialState_isReadable() {
        let seeded = ChartsPreferenceState(measure: .liters)
        let store = InMemoryChartsPreferences(initial: seeded)
        XCTAssertEqual(store.loadAll(), seeded)
    }

    // MARK: - UserDefaultsChartsPreferences

    func test_userDefaults_roundTrip() throws {
        let suite = UserDefaults(suiteName: "ChartsPreferencesTests-\(UUID().uuidString)")!
        defer { suite.removePersistentDomain(forName: suite.dictionaryRepresentation().description) }

        let key = "test.charts.prefs"
        let store = UserDefaultsChartsPreferences(userDefaults: suite, key: key)

        XCTAssertEqual(store.loadAll(), .empty)

        let state = ChartsPreferenceState(
            period: .thisMonth,
            measure: .spent,
            groupBy: .country,
            chartType: .bar,
            activeFilters: [ChartsFilter(kind: .country, value: "ES")]
        )
        store.save(state)

        // Re-instantiate to ensure persistence is via UserDefaults,
        // not in-memory caching.
        let fresh = UserDefaultsChartsPreferences(userDefaults: suite, key: key)
        XCTAssertEqual(fresh.loadAll(), state)
    }

    func test_userDefaults_corruptData_fallsBackToEmpty() {
        let suite = UserDefaults(suiteName: "ChartsPreferencesTests-corrupt-\(UUID().uuidString)")!
        let key = "test.charts.prefs.corrupt"
        suite.set(Data([0x01, 0x02, 0x03]), forKey: key)

        let store = UserDefaultsChartsPreferences(userDefaults: suite, key: key)
        XCTAssertEqual(store.loadAll(), .empty)
    }
}
