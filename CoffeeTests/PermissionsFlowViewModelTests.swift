import XCTest
@testable import Coffee

@MainActor
final class PermissionsFlowViewModelTests: XCTestCase {

    // MARK: - start()

    func test_start_bothUndetermined_staysOnLocation() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .location)
        XCTAssertEqual(vm.locationStatus, .notDetermined)
        XCTAssertEqual(vm.notificationStatus, .notDetermined)
    }

    func test_start_locationAlreadyGranted_advancesToNotifications() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .notifications)
    }

    func test_start_bothGranted_finishesImmediately() async {
        let captured = CapturedCompletion()
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock(initial: .granted),
            onCompleted: { captured.called = true }
        )
        await vm.start()
        XCTAssertTrue(vm.isFinished)
        XCTAssertTrue(captured.called)
    }

    // MARK: - primaryTapped

    func test_primaryTapped_requestsLocation_whenCanRequest() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(
                initial: .notDetermined,
                scenario: .grantsOnRequest
            ),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        XCTAssertEqual(vm.primaryAction, .request)

        await vm.primaryTapped()
        XCTAssertEqual(vm.locationStatus, .granted)
        XCTAssertEqual(vm.currentStep, .notifications)
        XCTAssertFalse(vm.isRequesting)
    }

    func test_primaryTapped_denial_stillAdvances() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(
                initial: .notDetermined,
                scenario: .deniesOnRequest
            ),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        await vm.primaryTapped()
        XCTAssertEqual(vm.locationStatus, .denied)
        XCTAssertEqual(vm.currentStep, .notifications)
    }

    func test_primaryAction_isOpenSettings_whenAlreadyDenied() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .denied),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .location)
        XCTAssertEqual(vm.primaryAction, .openSettings)
    }

    // MARK: - skipTapped

    func test_skipTapped_onLocation_advancesToNotifications() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        vm.skipTapped()
        XCTAssertEqual(vm.currentStep, .notifications)
        XCTAssertFalse(vm.isFinished)
    }

    func test_skipTapped_onNotifications_finishes() async {
        let captured = CapturedCompletion()
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock(),
            onCompleted: { captured.called = true }
        )
        await vm.start()
        vm.skipTapped()  // location -> notifications
        vm.skipTapped()  // notifications -> finish
        XCTAssertTrue(vm.isFinished)
        XCTAssertTrue(captured.called)
    }

    // MARK: - progressFraction

    func test_progressFraction_halfOnLocation_fullOnNotifications() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock()
        )
        await vm.start()
        XCTAssertEqual(vm.progressFraction, 0.5, accuracy: 0.001)
        vm.skipTapped()
        XCTAssertEqual(vm.progressFraction, 1.0, accuracy: 0.001)
    }
}

@MainActor
private final class CapturedCompletion {
    var called = false
}
