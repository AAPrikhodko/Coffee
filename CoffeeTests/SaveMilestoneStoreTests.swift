import XCTest
@testable import Coffee

/// C98 — `SaveMilestoneStore` protocol + impls. Mirrors
/// `UnlockEventStoreTests` in shape (load/mark/idempotent/per-user/
/// seed/UD-shape).
final class SaveMilestoneStoreTests: XCTestCase {

    // MARK: - InMemory implementation

    func test_inMemory_freshLoadReturnsEmptySet() {
        let store = InMemorySaveMilestoneStore()
        XCTAssertTrue(store.loadFiredIDs(for: "u1").isEmpty)
    }

    func test_inMemory_markPersistsAndUnion() {
        let store = InMemorySaveMilestoneStore()
        store.markFired(["firstCup"], for: "u1")
        store.markFired(["cupTotal:10"], for: "u1")
        XCTAssertEqual(
            store.loadFiredIDs(for: "u1"),
            ["firstCup", "cupTotal:10"]
        )
    }

    func test_inMemory_perUserIsolation() {
        let store = InMemorySaveMilestoneStore()
        store.markFired(["firstCup"], for: "alice")
        store.markFired(["streak:7"], for: "bob")
        XCTAssertEqual(store.loadFiredIDs(for: "alice"), ["firstCup"])
        XCTAssertEqual(store.loadFiredIDs(for: "bob"), ["streak:7"])
    }

    func test_inMemory_rotationIndexIncrementsAndIsPerUser() {
        let store = InMemorySaveMilestoneStore()
        XCTAssertEqual(store.nextToastRotationIndex(for: "u1"), 0)
        XCTAssertEqual(store.nextToastRotationIndex(for: "u1"), 1)
        XCTAssertEqual(store.nextToastRotationIndex(for: "u1"), 2)
        // Different user starts fresh.
        XCTAssertEqual(store.nextToastRotationIndex(for: "u2"), 0)
        XCTAssertEqual(store.nextToastRotationIndex(for: "u1"), 3)
    }

    // MARK: - UserDefaults implementation

    func test_userDefaults_persistedShapeIsSortedArray() throws {
        let suite = "SaveMilestoneStoreTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = UserDefaultsSaveMilestoneStore(defaults: defaults)

        store.markFired(["streak:7", "firstCup", "cupTotal:10"], for: "u1")
        let key = UserDefaultsSaveMilestoneStore.firedIDsKey(for: "u1")
        let raw = defaults.array(forKey: key) as? [String]
        XCTAssertEqual(raw, ["cupTotal:10", "firstCup", "streak:7"])
    }
}
