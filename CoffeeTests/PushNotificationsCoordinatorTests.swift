import XCTest
@testable import Coffee

/// C146a: "Want to try" pushes — asked once after joining, switched
/// in Settings, the device forgotten on sign-out.
@MainActor
final class PushNotificationsCoordinatorTests: XCTestCase {

    private func make(
        permission: NotificationPermissionServiceMock = NotificationPermissionServiceMock(),
        devices: PushDeviceServiceMock = PushDeviceServiceMock(),
        store: InMemoryPushPreferenceStore = InMemoryPushPreferenceStore()
    ) -> PushNotificationsCoordinator {
        PushNotificationsCoordinator(userID: "u1", permission: permission, devices: devices, store: store)
    }

    func testJoiningAsksOnceAndRegistersTheDevice() async {
        let devices = PushDeviceServiceMock()
        let store = InMemoryPushPreferenceStore()
        let coordinator = make(devices: devices, store: store)

        await coordinator.offerAfterJoining()

        XCTAssertTrue(coordinator.isEnabled)
        XCTAssertEqual(store.wantsCheersPushes(for: "u1"), true)
        let tokens = await devices.tokens(for: "u1")
        XCTAssertEqual(tokens, ["token-1"])
    }

    func testJoiningAgainAfterSayingNoDoesNotAsk() async {
        let permission = NotificationPermissionServiceMock()
        let store = InMemoryPushPreferenceStore()
        store.setWantsCheersPushes(false, for: "u1")
        let coordinator = make(permission: permission, store: store)

        await coordinator.offerAfterJoining()

        XCTAssertFalse(coordinator.isEnabled)
        let status = await permission.currentStatus()
        XCTAssertEqual(status, .notDetermined)
    }

    func testDeniedInIOSShowsAsBlocked() async {
        let devices = PushDeviceServiceMock()
        let coordinator = make(permission: NotificationPermissionServiceMock(scenario: .deniesOnRequest), devices: devices)

        await coordinator.enable()

        XCTAssertFalse(coordinator.isEnabled)
        XCTAssertTrue(coordinator.isBlockedBySystem)
        let tokens = await devices.tokens(for: "u1")
        XCTAssertTrue(tokens.isEmpty)
    }

    func testSwitchingOffRemovesTheDevice() async {
        let devices = PushDeviceServiceMock()
        let store = InMemoryPushPreferenceStore()
        let coordinator = make(devices: devices, store: store)
        await coordinator.enable()

        await coordinator.disable()

        XCTAssertFalse(coordinator.isEnabled)
        XCTAssertEqual(store.wantsCheersPushes(for: "u1"), false)
        let tokens = await devices.tokens(for: "u1")
        XCTAssertTrue(tokens.isEmpty)
    }

    func testSignOutForgetsTheDeviceButKeepsTheChoice() async {
        let devices = PushDeviceServiceMock()
        let store = InMemoryPushPreferenceStore()
        let coordinator = make(devices: devices, store: store)
        await coordinator.enable()

        await coordinator.forgetDevice()

        let tokens = await devices.tokens(for: "u1")
        XCTAssertTrue(tokens.isEmpty)
        XCTAssertEqual(store.wantsCheersPushes(for: "u1"), true)
    }

    func testLaunchReRegistersWhenAllowed() async {
        let devices = PushDeviceServiceMock()
        let store = InMemoryPushPreferenceStore()
        store.setWantsCheersPushes(true, for: "u1")
        let coordinator = make(permission: NotificationPermissionServiceMock(initial: .granted), devices: devices, store: store)

        await coordinator.start()

        XCTAssertTrue(coordinator.isEnabled)
        let tokens = await devices.tokens(for: "u1")
        XCTAssertEqual(tokens, ["token-1"])
    }

    func testJoiningTheFeedOffersPushesButResumingDoesNot() async {
        let coordinator = CommunitySharingCoordinator(
            userID: "u1", isPermanentAccount: true, service: CommunityServiceMock(),
            store: InMemoryCommunitySharingDecisionStore()
        )
        var offers = 0
        coordinator.onJoined = { offers += 1 }
        let details = CommunityPublicDetails(displayName: "Andrei P.", avatarURL: nil, countryCode: "GE", achievementIDs: [])
        let task = Task { await coordinator.start() }
        try? await Task.sleep(for: .milliseconds(50))

        await coordinator.share(details)
        await coordinator.stopSharing()
        await coordinator.share(details)
        task.cancel()

        XCTAssertEqual(offers, 1)
    }
}
