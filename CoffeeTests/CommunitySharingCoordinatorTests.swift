import XCTest
@testable import Coffee

/// C138 — "ask once, then share by default".
@MainActor
final class CommunitySharingCoordinatorTests: XCTestCase {

    private let details = CommunityPublicDetails(
        displayName: "Andrei P.", avatarURL: nil, countryCode: "GE", achievementIDs: ["newcomer"]
    )

    private func makeCoordinator(
        permanent: Bool = true,
        service: CommunityServiceMock = CommunityServiceMock(),
        store: InMemoryCommunitySharingDecisionStore = InMemoryCommunitySharingDecisionStore()
    ) -> CommunitySharingCoordinator {
        CommunitySharingCoordinator(userID: "u1", isPermanentAccount: permanent, service: service, store: store)
    }

    /// Lets `start()` read the first stream value.
    private func load(_ coordinator: CommunitySharingCoordinator) async {
        let task = Task { await coordinator.start() }
        for _ in 0..<50 where !coordinator.hasLoadedMembership {
            await Task.yield()
        }
        _ = task
    }

    func testPromptIsDueOnceMembershipIsKnown() async {
        let coordinator = makeCoordinator()
        XCTAssertFalse(coordinator.needsPrompt, "never before the server answered")
        await load(coordinator)
        XCTAssertTrue(coordinator.needsPrompt)
    }

    func testGuestsAreNeverAskedUntilTheyLinkAnAccount() async {
        let coordinator = makeCoordinator(permanent: false)
        await load(coordinator)
        XCTAssertFalse(coordinator.needsPrompt)
        coordinator.isPermanentAccount = true
        XCTAssertTrue(coordinator.needsPrompt)
    }

    func testShareJoinsAndIsRemembered() async throws {
        let service = CommunityServiceMock()
        let store = InMemoryCommunitySharingDecisionStore()
        let coordinator = makeCoordinator(service: service, store: store)
        await load(coordinator)

        let shared = await coordinator.share(details)
        XCTAssertTrue(shared)
        XCTAssertTrue(coordinator.isSharing)
        XCTAssertFalse(coordinator.needsPrompt)
        XCTAssertEqual(store.decision(for: "u1"), .shared)
        let profile = try await service.loadProfile(for: "u1")
        XCTAssertEqual(profile?.displayName, "Andrei P.")
    }

    func testNotNowIsRememberedAndNeverAskedAgain() async {
        let store = InMemoryCommunitySharingDecisionStore()
        let coordinator = makeCoordinator(store: store)
        await load(coordinator)
        coordinator.decline()
        XCTAssertFalse(coordinator.needsPrompt)

        let next = makeCoordinator(store: store)
        await load(next)
        XCTAssertFalse(next.needsPrompt)
    }

    func testAnExistingMemberIsNotAskedOnAFreshInstall() async {
        let service = CommunityServiceMock()
        _ = try? await service.join(CommunityJoinRequest(
            userID: "u1", displayName: "Andrei P.", avatarURL: nil, countryCode: "GE", achievementIDs: []
        ))
        let store = InMemoryCommunitySharingDecisionStore()
        let coordinator = makeCoordinator(service: service, store: store)
        await load(coordinator)
        XCTAssertFalse(coordinator.needsPrompt)
        XCTAssertTrue(coordinator.isSharing)
        XCTAssertEqual(store.decision(for: "u1"), .shared)
    }

    func testShareNeedsAName() async {
        let coordinator = makeCoordinator()
        await load(coordinator)
        let noName = CommunityPublicDetails(displayName: nil, avatarURL: nil, countryCode: "GE", achievementIDs: [])
        let shared = await coordinator.share(noName)
        XCTAssertFalse(shared)
        XCTAssertEqual(coordinator.failure, .nameMissing)
        XCTAssertFalse(coordinator.isSharing)
    }

    func testGuestShareIsRefused() async {
        let coordinator = makeCoordinator(permanent: false)
        let shared = await coordinator.share(details)
        XCTAssertFalse(shared)
        XCTAssertEqual(coordinator.failure, .accountRequired)
    }

    /// 2026-12-16: off is a pause — the profile (and the posts) stay,
    /// new records stop; on again lifts it without a second profile.
    func testStopSharingPausesAndShareResumes() async throws {
        let service = CommunityServiceMock()
        let store = InMemoryCommunitySharingDecisionStore()
        let coordinator = makeCoordinator(service: service, store: store)
        await load(coordinator)
        await coordinator.share(details)

        await coordinator.stopSharing()
        XCTAssertFalse(coordinator.isSharing)
        XCTAssertTrue(coordinator.isMember)
        let paused = try await service.loadProfile(for: "u1")
        XCTAssertEqual(paused?.sharingPaused, true)

        let resumed = await coordinator.share(details)
        XCTAssertTrue(resumed)
        XCTAssertTrue(coordinator.isSharing)
        let profile = try await service.loadProfile(for: "u1")
        XCTAssertEqual(profile?.sharingPaused, false)
        XCTAssertEqual(store.decision(for: "u1"), .shared)
    }

    /// C146: joining is logged once; resuming a pause is not a join.
    func testJoiningIsLogged() async {
        let analytics = AnalyticsServiceMock()
        let coordinator = CommunitySharingCoordinator(
            userID: "u1", isPermanentAccount: true, service: CommunityServiceMock(),
            store: InMemoryCommunitySharingDecisionStore(), analytics: analytics
        )
        await load(coordinator)
        await coordinator.share(details)
        await coordinator.stopSharing()
        await coordinator.share(details)
        XCTAssertEqual(analytics.events.map(\.name), ["community_joined"])
    }

    func testClearPostsWorksWhilePaused() async {
        let service = CommunityServiceMock()
        let coordinator = makeCoordinator(service: service)
        await load(coordinator)
        await coordinator.share(details)
        await coordinator.stopSharing()
        let cleared = await coordinator.clearPosts()
        XCTAssertTrue(cleared)
    }

    func testClearPostsKeepsSharingOn() async {
        let service = CommunityServiceMock()
        let coordinator = makeCoordinator(service: service)
        await load(coordinator)
        let beforeJoining = await coordinator.clearPosts()
        XCTAssertFalse(beforeJoining, "nothing to clear before joining")

        _ = await coordinator.share(details)
        let cleared = await coordinator.clearPosts()
        XCTAssertTrue(cleared)
        XCTAssertEqual(service.clearedPostsCount["u1"], 1)
        XCTAssertTrue(coordinator.isSharing)
        XCTAssertNil(coordinator.failure)
    }

    func testClearPostsReportsNetworkTrouble() async {
        let service = CommunityServiceMock()
        let coordinator = makeCoordinator(service: service)
        await load(coordinator)
        _ = await coordinator.share(details)
        service.failure = .networkUnavailable
        let cleared = await coordinator.clearPosts()
        XCTAssertFalse(cleared)
        XCTAssertEqual(coordinator.failure, .network)
    }

    func testSyncUpdatesOnlyWhenSomethingVisibleChanged() async throws {
        let service = CommunityServiceMock()
        let coordinator = makeCoordinator(service: service)
        await load(coordinator)
        await coordinator.share(details)

        let renamed = CommunityPublicDetails(
            displayName: "Andrei K.", avatarURL: nil, countryCode: "IT", achievementIDs: ["newcomer"]
        )
        await coordinator.sync(renamed)
        let profile = try await service.loadProfile(for: "u1")
        XCTAssertEqual(profile?.displayName, "Andrei K.")
        XCTAssertEqual(profile?.countryCode, "IT")
    }

    func testSyncIsANoOpForNonMembers() async throws {
        let service = CommunityServiceMock()
        let coordinator = makeCoordinator(service: service)
        await load(coordinator)
        await coordinator.sync(details)
        let profile = try await service.loadProfile(for: "u1")
        XCTAssertNil(profile)
    }

    func testPublicDetailsFromProfile() {
        let profile = UserProfile(
            userID: "u1", firstName: "Andrei", lastName: "Prikhodko", countryCode: "GE",
            baseCurrencyCode: "GEL", avatarURL: nil, privacyAcceptedAt: .now, createdAt: .now, updatedAt: .now
        )
        let details = CommunityPublicDetails(profile: profile, achievements: [])
        XCTAssertEqual(details.displayName, "Andrei P.")
        XCTAssertEqual(details.countryCode, "GE")
    }
}
