import XCTest
@testable import Coffee

/// Locks down the `createdAt`-preservation contract on the mock —
/// see the comment over `FirestoreUserProfileService.saveProfile(_:)`
/// for the production rationale. The mock has to mirror the same
/// semantics or wizard / re-onboarding flows wouldn't be testable
/// against it (router tests, ProfileSetupViewModel tests, etc.).
final class UserProfileServiceMockTests: XCTestCase {

    // MARK: - Helpers

    private static let registeredAt: Date = Date(timeIntervalSince1970: 1_777_550_400) // anchor
    private static let later: Date = Date(timeIntervalSince1970: 1_777_550_400 + 3600 * 24 * 7)

    private func profile(userID: String = "u1", createdAt: Date) -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: "Andrei",
            lastName: nil,
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: createdAt,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    // MARK: - createdAt preservation

    func test_saveProfile_firstSave_storesIncomingCreatedAt() async throws {
        let service = UserProfileServiceMock()
        let initial = profile(createdAt: Self.registeredAt)
        let saved = try await service.saveProfile(initial)
        XCTAssertEqual(saved.createdAt, Self.registeredAt)
        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertEqual(loaded?.createdAt, Self.registeredAt)
    }

    func test_saveProfile_resave_preservesOriginalCreatedAt() async throws {
        let service = UserProfileServiceMock()
        _ = try await service.saveProfile(profile(createdAt: Self.registeredAt))

        // Simulate a re-onboarding pass: the draft layer hands us the
        // same userID but a brand-new `createdAt = .now` (matches
        // `UserProfileDraft.build(userID:now:)`).
        let resaved = try await service.saveProfile(profile(createdAt: Self.later))
        XCTAssertEqual(
            resaved.createdAt,
            Self.registeredAt,
            "Re-save must preserve the original registration timestamp"
        )

        // Other fields still come from the new payload.
        XCTAssertEqual(resaved.updatedAt, Self.later)
    }

    func test_saveProfile_resame_createdAt_isNoOp() async throws {
        // Saving with the same createdAt as the existing doc should
        // pass through identically (no defensive copying surprises).
        let service = UserProfileServiceMock()
        let initial = profile(createdAt: Self.registeredAt)
        _ = try await service.saveProfile(initial)

        var updated = initial
        updated = UserProfile(
            userID: initial.userID,
            firstName: "Updated",
            lastName: initial.lastName,
            countryCode: initial.countryCode,
            baseCurrencyCode: initial.baseCurrencyCode,
            avatarURL: initial.avatarURL,
            privacyAcceptedAt: initial.privacyAcceptedAt,
            createdAt: initial.createdAt,
            updatedAt: Self.later
        )
        let saved = try await service.saveProfile(updated)
        XCTAssertEqual(saved.firstName, "Updated")
        XCTAssertEqual(saved.createdAt, Self.registeredAt)
        XCTAssertEqual(saved.updatedAt, Self.later)
    }

    func test_saveProfile_differentUser_doesNotInheritCreatedAt() async throws {
        let service = UserProfileServiceMock()
        _ = try await service.saveProfile(profile(userID: "u1", createdAt: Self.registeredAt))
        let other = try await service.saveProfile(profile(userID: "u2", createdAt: Self.later))
        XCTAssertEqual(other.createdAt, Self.later)
    }

    func test_saveProfile_broadcastsPreservedProfileToStream() async throws {
        let service = UserProfileServiceMock()
        let stream = service.profileStream(for: "u1")
        var iterator = stream.makeAsyncIterator()
        // Drain the initial seed (nil at first attach).
        _ = await iterator.next()

        _ = try await service.saveProfile(profile(createdAt: Self.registeredAt))
        let firstEmission = await iterator.next() ?? nil
        XCTAssertEqual(firstEmission?.createdAt, Self.registeredAt)

        // Re-save with a fresh (but ignored) createdAt — the listener
        // should see the preserved value.
        _ = try await service.saveProfile(profile(createdAt: Self.later))
        let secondEmission = await iterator.next() ?? nil
        XCTAssertEqual(secondEmission?.createdAt, Self.registeredAt)
    }
}
