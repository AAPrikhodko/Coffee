import XCTest
@testable import Coffee

@MainActor
final class PermissionsFlowViewModelTests: XCTestCase {

    // MARK: - start()

    /// 2026-12-16: no notifications ship yet, so the wizard does not
    /// ask for them.
    func testNotificationsStepIsOffByDefault() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock()
        )
        XCTAssertEqual(vm.steps, [.location])
        await vm.start()
        XCTAssertTrue(vm.isFinished)
    }

    func test_start_bothUndetermined_staysOnLocation() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .location)
        XCTAssertEqual(vm.locationStatus, .notDetermined)
        XCTAssertEqual(vm.notificationStatus, .notDetermined)
    }

    func test_start_locationAlreadyGranted_advancesToNotifications() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .notifications)
    }

    func test_start_bothGranted_finishesImmediately() async {
        let captured = CapturedCompletion()
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock(initial: .granted),
            asksAboutNotifications: true,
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
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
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
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
        )
        await vm.start()
        await vm.primaryTapped()
        XCTAssertEqual(vm.locationStatus, .denied)
        XCTAssertEqual(vm.currentStep, .notifications)
    }

    func test_primaryAction_isOpenSettings_whenAlreadyDenied() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .denied),
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
        )
        await vm.start()
        XCTAssertEqual(vm.currentStep, .location)
        XCTAssertEqual(vm.primaryAction, .openSettings)
    }

    // MARK: - skipTapped

    func test_skipTapped_onLocation_advancesToNotifications() async {
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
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
            asksAboutNotifications: true,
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
            notificationService: NotificationPermissionServiceMock(),
            asksAboutNotifications: true
        )
        await vm.start()
        XCTAssertEqual(vm.progressFraction, 0.5, accuracy: 0.001)
        vm.skipTapped()
        XCTAssertEqual(vm.progressFraction, 1.0, accuracy: 0.001)
    }

    // MARK: - C103 analytics consent step

    private func makeConsent(
        regionCode: String,
        decision: AnalyticsConsent? = nil
    ) -> (AnalyticsConsentCoordinator, AnalyticsServiceMock) {
        let service = AnalyticsServiceMock()
        let coordinator = AnalyticsConsentCoordinator(
            store: InMemoryAnalyticsConsentStore(decision: decision),
            service: service,
            regionCode: regionCode
        )
        return (coordinator, service)
    }

    private func makeFlow(
        analyticsConsent: AnalyticsConsentCoordinator?,
        onCompleted: (@MainActor () -> Void)? = nil
    ) -> PermissionsFlowViewModel {
        PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock(),
            analyticsConsent: analyticsConsent,
            asksAboutNotifications: true,
            onCompleted: onCompleted
        )
    }

    func test_steps_includeAnalyticsOnlyWhereConsentIsNeeded() {
        XCTAssertEqual(
            makeFlow(analyticsConsent: makeConsent(regionCode: "DE").0).steps,
            [.location, .notifications, .analytics]
        )
        XCTAssertEqual(
            makeFlow(analyticsConsent: makeConsent(regionCode: "US").0).steps,
            [.location, .notifications]
        )
        XCTAssertEqual(
            makeFlow(analyticsConsent: nil).steps,
            [.location, .notifications]
        )
    }

    /// Someone who already answered — in Settings, or on an earlier run
    /// of the wizard — must not be asked a second time.
    func test_steps_omitAnalyticsOnceAnswered() {
        let (consent, _) = makeConsent(regionCode: "DE", decision: .denied)
        XCTAssertEqual(makeFlow(analyticsConsent: consent).steps, [.location, .notifications])
    }

    func test_analyticsStep_isReachedAfterTheOSSteps() async {
        let vm = makeFlow(analyticsConsent: makeConsent(regionCode: "DE").0)
        await vm.start()

        XCTAssertEqual(vm.currentStep, .location)
        vm.skipTapped()
        XCTAssertEqual(vm.currentStep, .notifications)
        vm.skipTapped()
        XCTAssertEqual(vm.currentStep, .analytics)
        XCTAssertFalse(vm.isFinished)
    }

    /// The OS steps can be passed over when already granted; the
    /// consent card cannot, because a missing answer is why it is here.
    func test_analyticsStep_isNotSkippedWhenBothPermissionsAreGranted() async {
        let (consent, _) = makeConsent(regionCode: "DE")
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .granted),
            notificationService: NotificationPermissionServiceMock(initial: .granted),
            analyticsConsent: consent,
            asksAboutNotifications: true
        )
        await vm.start()

        XCTAssertEqual(vm.currentStep, .analytics)
        XCTAssertFalse(vm.isFinished)
    }

    func test_analyticsStep_primaryGrantsAndFinishes() async {
        let captured = CapturedCompletion()
        let (consent, service) = makeConsent(regionCode: "DE")
        let vm = makeFlow(analyticsConsent: consent, onCompleted: { captured.called = true })

        await vm.start()
        vm.skipTapped()
        vm.skipTapped()
        await vm.primaryTapped()

        XCTAssertEqual(consent.decision, .granted)
        XCTAssertEqual(service.collectionCalls, [true])
        XCTAssertTrue(vm.isFinished)
        XCTAssertTrue(captured.called)
    }

    /// "No thanks" is an answer, not a deferral — it has to be written
    /// down, or the next launch would ask again and, worse, collect in
    /// the meantime.
    func test_analyticsStep_secondaryRecordsARefusal() async {
        let (consent, service) = makeConsent(regionCode: "DE")
        let vm = makeFlow(analyticsConsent: consent)

        await vm.start()
        vm.skipTapped()
        vm.skipTapped()
        vm.skipTapped()

        XCTAssertEqual(consent.decision, .denied)
        XCTAssertEqual(service.collectionCalls, [false])
        XCTAssertTrue(vm.isFinished)
    }

    /// Skipping the location card must never be mistaken for a consent
    /// answer.
    func test_skippingOSSteps_doesNotTouchAnalyticsConsent() async {
        let (consent, service) = makeConsent(regionCode: "DE")
        let vm = makeFlow(analyticsConsent: consent)

        await vm.start()
        vm.skipTapped()
        vm.skipTapped()

        XCTAssertNil(consent.decision)
        XCTAssertEqual(service.collectionCalls, [])
    }

    /// There is nothing in iOS Settings to change for analytics, so the
    /// card must offer the answer itself rather than deep-linking out.
    func test_analyticsStep_primaryActionIsAlwaysRequest() async {
        let (consent, _) = makeConsent(regionCode: "DE")
        let vm = PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .denied),
            notificationService: NotificationPermissionServiceMock(initial: .denied),
            analyticsConsent: consent,
            asksAboutNotifications: true
        )
        await vm.start()
        vm.skipTapped()
        vm.skipTapped()

        XCTAssertEqual(vm.currentStep, .analytics)
        XCTAssertEqual(vm.primaryAction, .request)
    }

    func test_progressFraction_spansThreeStepsWhenConsentIsAsked() async {
        let vm = makeFlow(analyticsConsent: makeConsent(regionCode: "DE").0)
        await vm.start()

        XCTAssertEqual(vm.progressFraction, 1.0 / 3.0, accuracy: 0.001)
        vm.skipTapped()
        XCTAssertEqual(vm.progressFraction, 2.0 / 3.0, accuracy: 0.001)
        vm.skipTapped()
        XCTAssertEqual(vm.progressFraction, 1.0, accuracy: 0.001)
    }
}

@MainActor
private final class CapturedCompletion {
    var called = false
}
