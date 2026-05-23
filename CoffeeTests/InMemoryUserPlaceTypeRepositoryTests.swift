import XCTest
@testable import Coffee

@MainActor
final class InMemoryUserPlaceTypeRepositoryTests: XCTestCase {

    private static let userID = "user-1"

    private func samplePlace(
        id: UUID = UUID(),
        name: String = "Beach kiosk",
        emoji: String = "🏖️",
        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> UserPlaceType {
        UserPlaceType(id: id, name: name, emoji: emoji, createdAt: createdAt)
    }

    // MARK: - observe()

    func test_observe_emitsEmptyWhenNothingSeeded() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(initial, [])
    }

    func test_observe_emitsSeededEntriesOnSubscribe() async {
        let seed = samplePlace()
        let repo = InMemoryUserPlaceTypeRepository(seed: [Self.userID: [seed]])
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(Set(initial ?? []), [seed])
    }

    func test_observe_emitsAfterAdd() async throws {
        let repo = InMemoryUserPlaceTypeRepository()
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        // Drain the initial empty emission so we can assert the
        // delta from `add` rather than the seed snapshot.
        _ = await iterator.next()

        let added = samplePlace()
        try await repo.add(added, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [added])
    }

    func test_observe_emitsAfterDelete() async throws {
        let toKeep = samplePlace(name: "Home", emoji: "🏠")
        let toRemove = samplePlace(name: "Office", emoji: "🏢")
        let repo = InMemoryUserPlaceTypeRepository(
            seed: [Self.userID: [toKeep, toRemove]]
        )
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        _ = await iterator.next()

        try await repo.delete(id: toRemove.id, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [toKeep])
    }

    // MARK: - update()

    func test_update_replacesByIdAndPreservesCreatedAt() async throws {
        let original = samplePlace(name: "Bookshop café", emoji: "📚")
        let repo = InMemoryUserPlaceTypeRepository(seed: [Self.userID: [original]])

        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        _ = await iterator.next() // drain initial

        let edited = UserPlaceType(
            id: original.id,
            name: "Bookshop & café",
            emoji: "🍵",
            createdAt: original.createdAt
        )
        try await repo.update(edited, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
        XCTAssertEqual(next?.first?.id, original.id)
        XCTAssertEqual(next?.first?.name, "Bookshop & café")
        XCTAssertEqual(next?.first?.emoji, "🍵")
        XCTAssertEqual(next?.first?.createdAt, original.createdAt)
    }

    // MARK: - User isolation

    func test_observe_isolatesUsers() async throws {
        let alice = samplePlace(name: "Alice cafe", emoji: "☕")
        let bob = samplePlace(name: "Bob bar", emoji: "🍸")
        let repo = InMemoryUserPlaceTypeRepository(
            seed: ["alice": [alice], "bob": [bob]]
        )

        let aliceInitial = await firstEmission(repo.observe(userID: "alice"))
        let bobInitial = await firstEmission(repo.observe(userID: "bob"))

        XCTAssertEqual(Set(aliceInitial ?? []), [alice])
        XCTAssertEqual(Set(bobInitial ?? []), [bob])
    }

    // MARK: - Helpers

    private func firstEmission(_ stream: AsyncStream<[UserPlaceType]>) async -> [UserPlaceType]? {
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
