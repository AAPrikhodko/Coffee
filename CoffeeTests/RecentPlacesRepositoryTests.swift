import XCTest
@testable import Coffee

final class RecentPlacesRepositoryTests: XCTestCase {

    private static func place(_ name: String, id: UUID = UUID()) -> Location.Place {
        Location.Place(
            id: id,
            name: name,
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "\(name) address",
            placeTypeID: "cafe"
        )
    }

    private func firstSnapshot<T>(_ stream: AsyncStream<T>) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { for await element in stream { return element }; return nil }
            group.addTask { try? await Task.sleep(for: .seconds(1)); return nil }
            let result = await group.next()
            group.cancelAll()
            return result ?? nil
        }
    }

    func test_observe_emitsEmpty_whenNoSeed() async {
        let repo = Location.InMemoryRecentPlacesRepository()
        let stream = repo.observe(userID: "u1")
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first?.count, 0)
    }

    func test_observe_emitsSeed() async {
        let seedPlace = Self.place("Seed")
        let recent = Location.RecentPlace(place: seedPlace, lastUsedAt: Date())
        let repo = Location.InMemoryRecentPlacesRepository(seed: ["u1": [recent]])
        var iter = repo.observe(userID: "u1").makeAsyncIterator()
        let first = await iter.next()
        XCTAssertEqual(first?.count, 1)
        XCTAssertEqual(first?.first?.place.id, seedPlace.id)
    }

    func test_upsert_dedupesByPlaceID() async throws {
        let repo = Location.InMemoryRecentPlacesRepository()
        let placeID = UUID()
        let p1 = Self.place("Cafe", id: placeID)
        let p2 = Self.place("Cafe Renamed", id: placeID)

        try await repo.upsert(p1, userID: "u1", now: Date(timeIntervalSince1970: 1))
        try await repo.upsert(p2, userID: "u1", now: Date(timeIntervalSince1970: 2))

        var iter = repo.observe(userID: "u1").makeAsyncIterator()
        let snapshot = await iter.next()
        XCTAssertEqual(snapshot?.count, 1, "Same id must collapse to a single entry")
        XCTAssertEqual(snapshot?.first?.place.name, "Cafe Renamed")
    }

    func test_upsert_trimsToCap() async throws {
        let repo = Location.InMemoryRecentPlacesRepository()
        // Insert cap+2 distinct places, with strictly increasing
        // timestamps so the newest survives the trim.
        for i in 0..<(Location.recentPlacesCap + 2) {
            try await repo.upsert(
                Self.place("P\(i)"),
                userID: "u1",
                now: Date(timeIntervalSince1970: TimeInterval(i))
            )
        }
        var iter = repo.observe(userID: "u1").makeAsyncIterator()
        let snapshot = await iter.next()
        XCTAssertEqual(snapshot?.count, Location.recentPlacesCap)
        // Newest first, so the latest insert (P{cap+1}) is on top.
        XCTAssertEqual(snapshot?.first?.place.name, "P\(Location.recentPlacesCap + 1)")
    }

    func test_delete_removesEntry() async throws {
        let repo = Location.InMemoryRecentPlacesRepository()
        let p = Self.place("X")
        try await repo.upsert(p, userID: "u1", now: Date())

        try await repo.delete(id: p.id, userID: "u1")

        var iter = repo.observe(userID: "u1").makeAsyncIterator()
        let snapshot = await iter.next()
        XCTAssertEqual(snapshot?.count, 0)
    }
}
