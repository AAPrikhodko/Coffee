import XCTest
@testable import Coffee

/// Unit tests for the `UnlockEventStore` protocol + both
/// implementations (`UserDefaultsUnlockEventStore` and
/// `InMemoryUnlockEventStore`). C85.
///
/// The tests mostly cover invariants that `HomeViewModel` relies on
/// when running its bootstrap-vs-diff state machine — fresh users
/// see empty sets, marks merge (no overwrite), per-user keys don't
/// leak, and an empty mark is a no-op.
final class UnlockEventStoreTests: XCTestCase {

    // MARK: - InMemory implementation

    func test_inMemory_freshLoadReturnsEmptySet() {
        let store = InMemoryUnlockEventStore()
        XCTAssertTrue(store.loadCelebratedIDs(for: "u1").isEmpty)
    }

    func test_inMemory_markPersistsAndUnion() {
        let store = InMemoryUnlockEventStore()
        store.markCelebrated(["newcomer"], for: "u1")
        store.markCelebrated(["traveller"], for: "u1")
        XCTAssertEqual(
            store.loadCelebratedIDs(for: "u1"),
            ["newcomer", "traveller"]
        )
    }

    func test_inMemory_markIsIdempotent() {
        let store = InMemoryUnlockEventStore()
        store.markCelebrated(["newcomer"], for: "u1")
        store.markCelebrated(["newcomer"], for: "u1")
        XCTAssertEqual(store.loadCelebratedIDs(for: "u1"), ["newcomer"])
    }

    func test_inMemory_emptyMarkIsNoOp() {
        let store = InMemoryUnlockEventStore()
        store.markCelebrated([], for: "u1")
        XCTAssertTrue(store.loadCelebratedIDs(for: "u1").isEmpty)
    }

    func test_inMemory_perUserIsolation() {
        let store = InMemoryUnlockEventStore()
        store.markCelebrated(["newcomer"], for: "alice")
        store.markCelebrated(["traveller"], for: "bob")
        XCTAssertEqual(store.loadCelebratedIDs(for: "alice"), ["newcomer"])
        XCTAssertEqual(store.loadCelebratedIDs(for: "bob"), ["traveller"])
        XCTAssertTrue(store.loadCelebratedIDs(for: "carol").isEmpty)
    }

    func test_inMemory_seedIsRespected() {
        let store = InMemoryUnlockEventStore(
            seed: ["u1": ["newcomer", "drinkLover"]]
        )
        XCTAssertEqual(
            store.loadCelebratedIDs(for: "u1"),
            ["newcomer", "drinkLover"]
        )
    }

    func test_inMemory_resetWipesUser() {
        let store = InMemoryUnlockEventStore()
        store.markCelebrated(["newcomer"], for: "u1")
        store.reset(for: "u1")
        XCTAssertTrue(store.loadCelebratedIDs(for: "u1").isEmpty)
    }

    // MARK: - UserDefaults implementation

    /// Returns a scoped suite + cleanup block so each test starts
    /// with a clean slate without touching `.standard`.
    private func scopedDefaults(
        function: String = #function
    ) -> (defaults: UserDefaults, cleanup: () -> Void) {
        let suiteName = "test.unlockEventStore.\(function)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, { defaults.removePersistentDomain(forName: suiteName) })
    }

    func test_userDefaults_freshLoadReturnsEmptySet() {
        let (defaults, cleanup) = scopedDefaults()
        defer { cleanup() }
        let store = UserDefaultsUnlockEventStore(defaults: defaults)
        XCTAssertTrue(store.loadCelebratedIDs(for: "u1").isEmpty)
    }

    func test_userDefaults_markRoundTripsAndUnions() {
        let (defaults, cleanup) = scopedDefaults()
        defer { cleanup() }
        let store = UserDefaultsUnlockEventStore(defaults: defaults)
        store.markCelebrated(["newcomer"], for: "u1")
        store.markCelebrated(["traveller", "newcomer"], for: "u1")
        XCTAssertEqual(
            store.loadCelebratedIDs(for: "u1"),
            ["newcomer", "traveller"]
        )
    }

    func test_userDefaults_perUserKeysDoNotLeak() {
        let (defaults, cleanup) = scopedDefaults()
        defer { cleanup() }
        let store = UserDefaultsUnlockEventStore(defaults: defaults)
        store.markCelebrated(["newcomer"], for: "alice")
        store.markCelebrated(["traveller"], for: "bob")
        XCTAssertEqual(store.loadCelebratedIDs(for: "alice"), ["newcomer"])
        XCTAssertEqual(store.loadCelebratedIDs(for: "bob"), ["traveller"])
    }

    func test_userDefaults_emptyMarkIsNoOp() {
        let (defaults, cleanup) = scopedDefaults()
        defer { cleanup() }
        let store = UserDefaultsUnlockEventStore(defaults: defaults)
        store.markCelebrated([], for: "u1")
        // No key should have been written.
        XCTAssertNil(defaults.array(
            forKey: UserDefaultsUnlockEventStore.storageKey(for: "u1")
        ))
    }

    func test_userDefaults_persistedShapeIsSortedArray() {
        // Writing the same set twice in different orders should produce
        // the same on-disk representation. Useful when comparing snapshots
        // in debugging / future schema work.
        let (defaults, cleanup) = scopedDefaults()
        defer { cleanup() }
        let store = UserDefaultsUnlockEventStore(defaults: defaults)
        store.markCelebrated(["traveller", "newcomer", "explorer"], for: "u1")
        let stored = defaults.array(
            forKey: UserDefaultsUnlockEventStore.storageKey(for: "u1")
        ) as? [String]
        XCTAssertEqual(stored, ["explorer", "newcomer", "traveller"])
    }

    func test_userDefaults_storageKeyHandlesEmptyUserID() {
        XCTAssertEqual(
            UserDefaultsUnlockEventStore.storageKey(for: ""),
            "achievements.unlocked._anonymous"
        )
        XCTAssertEqual(
            UserDefaultsUnlockEventStore.storageKey(for: "abc123"),
            "achievements.unlocked.abc123"
        )
    }
}
