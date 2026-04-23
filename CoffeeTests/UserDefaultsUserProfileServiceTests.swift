import XCTest
@testable import Coffee

final class UserDefaultsUserProfileServiceTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "UserDefaultsUserProfileServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    private func profile(_ userID: String = "u1", first: String = "Andrei") -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: first,
            lastName: nil,
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    func test_loadProfile_returnsNilBeforeAnySave() async throws {
        let service = UserDefaultsUserProfileService(defaults: defaults)
        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertNil(loaded)
    }

    func test_saveAndLoad_roundTripsViaJSON() async throws {
        let service = UserDefaultsUserProfileService(defaults: defaults)
        let original = profile()

        _ = try await service.saveProfile(original)
        let loaded = try await service.loadProfile(for: original.userID)
        XCTAssertEqual(loaded, original)
    }

    func test_separateUsers_doNotCollide() async throws {
        let service = UserDefaultsUserProfileService(defaults: defaults)
        let a = profile("u-a", first: "Anna")
        let b = profile("u-b", first: "Boris")

        _ = try await service.saveProfile(a)
        _ = try await service.saveProfile(b)

        let loadedA = try await service.loadProfile(for: "u-a")
        let loadedB = try await service.loadProfile(for: "u-b")
        XCTAssertEqual(loadedA?.firstName, "Anna")
        XCTAssertEqual(loadedB?.firstName, "Boris")
    }

    func test_delete_removesPersistedBlob() async throws {
        let service = UserDefaultsUserProfileService(defaults: defaults)
        let original = profile()
        _ = try await service.saveProfile(original)

        service.deleteProfile(for: original.userID)
        let loaded = try await service.loadProfile(for: original.userID)
        XCTAssertNil(loaded)
    }

    func test_profileStream_yieldsInitialValueAndUpdates() async throws {
        let service = UserDefaultsUserProfileService(defaults: defaults)
        // Seed before streaming — the initial yield must carry it.
        let seed = profile()
        _ = try await service.saveProfile(seed)

        let stream = service.profileStream(for: seed.userID)
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, .some(seed))

        // Update and verify the stream receives the new value.
        let updated = UserProfile(
            userID: seed.userID,
            firstName: "Updated",
            lastName: seed.lastName,
            countryCode: seed.countryCode,
            baseCurrencyCode: seed.baseCurrencyCode,
            avatarURL: seed.avatarURL,
            privacyAcceptedAt: seed.privacyAcceptedAt,
            createdAt: seed.createdAt,
            updatedAt: Date()
        )
        _ = try await service.saveProfile(updated)

        let next = await iterator.next()
        XCTAssertEqual(next??.firstName, "Updated")
    }
}
