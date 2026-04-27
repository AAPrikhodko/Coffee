import XCTest
@testable import Coffee

@MainActor
final class InMemoryUserDrinkSizeRepositoryTests: XCTestCase {

    private static let userID = "user-1"

    private func sampleSize(
        id: UUID = UUID(),
        volumeML: Int = 350,
        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> UserDrinkSize {
        UserDrinkSize(id: id, volumeML: volumeML, createdAt: createdAt)
    }

    // MARK: - observe()

    func test_observe_emitsEmptyWhenNothingSeeded() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(initial, [])
    }

    func test_observe_emitsSeededEntriesOnSubscribe() async {
        let seed = sampleSize()
        let repo = InMemoryUserDrinkSizeRepository(seed: [Self.userID: [seed]])
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(Set(initial ?? []), [seed])
    }

    func test_observe_emitsAfterAdd() async throws {
        let repo = InMemoryUserDrinkSizeRepository()
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        // Drain the initial empty emission.
        _ = await iterator.next()

        let added = sampleSize()
        try await repo.add(added, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [added])
    }

    func test_observe_emitsAfterDelete() async throws {
        let toKeep = sampleSize(volumeML: 100)
        let toRemove = sampleSize(volumeML: 250)
        let repo = InMemoryUserDrinkSizeRepository(
            seed: [Self.userID: [toKeep, toRemove]]
        )
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        _ = await iterator.next()

        try await repo.delete(id: toRemove.id, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [toKeep])
    }

    // MARK: - User isolation

    func test_observe_isolatesUsers() async throws {
        let alice = sampleSize(volumeML: 100)
        let bob = sampleSize(volumeML: 250)
        let repo = InMemoryUserDrinkSizeRepository(
            seed: ["alice": [alice], "bob": [bob]]
        )

        let aliceInitial = await firstEmission(repo.observe(userID: "alice"))
        let bobInitial = await firstEmission(repo.observe(userID: "bob"))

        XCTAssertEqual(Set(aliceInitial ?? []), [alice])
        XCTAssertEqual(Set(bobInitial ?? []), [bob])
    }

    // MARK: - Helpers

    private func firstEmission(_ stream: AsyncStream<[UserDrinkSize]>) async -> [UserDrinkSize]? {
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
