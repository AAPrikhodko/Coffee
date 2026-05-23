import XCTest
@testable import Coffee

@MainActor
final class InMemoryUserDrinkTypeRepositoryTests: XCTestCase {

    private static let userID = "user-1"

    private func sampleType(
        id: UUID = UUID(),
        name: String = "Matcha Latte",
        emoji: String = "🍵",
        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> UserDrinkType {
        UserDrinkType(id: id, name: name, emoji: emoji, createdAt: createdAt)
    }

    // MARK: - observe()

    func test_observe_emitsEmptyWhenNothingSeeded() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(initial, [])
    }

    func test_observe_emitsSeededEntriesOnSubscribe() async {
        let seed = sampleType()
        let repo = InMemoryUserDrinkTypeRepository(seed: [Self.userID: [seed]])
        let initial = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(Set(initial ?? []), [seed])
    }

    func test_observe_emitsAfterAdd() async throws {
        let repo = InMemoryUserDrinkTypeRepository()
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()

        // Drain the initial empty emission.
        _ = await iterator.next()

        let added = sampleType()
        try await repo.add(added, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [added])
    }

    func test_observe_emitsAfterDelete() async throws {
        let toKeep = sampleType(name: "Espresso", emoji: "☕")
        let toRemove = sampleType(name: "Mocha", emoji: "🍫")
        let repo = InMemoryUserDrinkTypeRepository(
            seed: [Self.userID: [toKeep, toRemove]]
        )
        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()

        // Drain initial.
        _ = await iterator.next()

        try await repo.delete(id: toRemove.id, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(Set(next ?? []), [toKeep])
    }

    // MARK: - update()

    func test_update_replacesByIdAndPreservesCreatedAt() async throws {
        let original = sampleType(name: "Matcha Latte", emoji: "🍵")
        let repo = InMemoryUserDrinkTypeRepository(seed: [Self.userID: [original]])

        var iterator = repo.observe(userID: Self.userID).makeAsyncIterator()
        _ = await iterator.next() // drain initial

        // Caller's contract: rebuild value-object preserving id +
        // createdAt, change name + emoji. Mirrors what
        // `MyCatalogsViewModel.updateDrinkType` does.
        let edited = UserDrinkType(
            id: original.id,
            name: "Matcha (cold)",
            emoji: "🥤",
            createdAt: original.createdAt
        )
        try await repo.update(edited, userID: Self.userID)

        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
        XCTAssertEqual(next?.first?.id, original.id)
        XCTAssertEqual(next?.first?.name, "Matcha (cold)")
        XCTAssertEqual(next?.first?.emoji, "🥤")
        XCTAssertEqual(next?.first?.createdAt, original.createdAt)
    }

    func test_update_doesNotMutateOtherEntries() async throws {
        let kept = sampleType(name: "Espresso", emoji: "☕")
        let target = sampleType(name: "Mocha", emoji: "🍫")
        let repo = InMemoryUserDrinkTypeRepository(seed: [Self.userID: [kept, target]])

        let edited = UserDrinkType(
            id: target.id,
            name: "Mocha (decaf)",
            emoji: "🍫",
            createdAt: target.createdAt
        )
        try await repo.update(edited, userID: Self.userID)

        let snapshot = await firstEmission(repo.observe(userID: Self.userID)) ?? []
        XCTAssertEqual(Set(snapshot.map(\.id)), Set([kept.id, target.id]))
        XCTAssertEqual(snapshot.first(where: { $0.id == kept.id })?.name, "Espresso")
        XCTAssertEqual(snapshot.first(where: { $0.id == target.id })?.name, "Mocha (decaf)")
    }

    // MARK: - User isolation

    func test_observe_isolatesUsers() async throws {
        let alice = sampleType(name: "Alice's drink")
        let bob = sampleType(name: "Bob's drink")
        let repo = InMemoryUserDrinkTypeRepository(
            seed: ["alice": [alice], "bob": [bob]]
        )

        let aliceInitial = await firstEmission(repo.observe(userID: "alice"))
        let bobInitial = await firstEmission(repo.observe(userID: "bob"))

        XCTAssertEqual(Set(aliceInitial ?? []), [alice])
        XCTAssertEqual(Set(bobInitial ?? []), [bob])
    }

    // MARK: - Helpers

    private func firstEmission(_ stream: AsyncStream<[UserDrinkType]>) async -> [UserDrinkType]? {
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
