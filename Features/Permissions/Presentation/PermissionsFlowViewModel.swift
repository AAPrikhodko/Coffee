import Foundation
import Observation
import UIKit

/// Coordinates the two-step permissions wizard (location → notifications).
///
/// Per step the view model tracks:
/// - `status` — the underlying system state (notDetermined / granted / denied / restricted).
/// - `isRequesting` — true while the system dialog is on screen.
///
/// When `currentStep` advances to a step whose status is already `.granted`
/// (e.g. user approved through Settings in a previous session), the step
/// is skipped automatically — no need to render a card the user cannot
/// meaningfully act on.
@MainActor
@Observable
public final class PermissionsFlowViewModel {

    // MARK: - Step

    public enum Step: Int, CaseIterable, Sendable {
        case location = 0
        case notifications = 1

        public var number: Int { rawValue + 1 }
        public static let total: Int = allCases.count
    }

    // MARK: - Dependencies

    private let locationService: LocationPermissionService
    private let notificationService: NotificationPermissionService
    private let onCompleted: (@MainActor () -> Void)?

    // MARK: - Observable state

    public private(set) var currentStep: Step = .location
    public private(set) var locationStatus: PermissionStatus = .notDetermined
    public private(set) var notificationStatus: PermissionStatus = .notDetermined
    public private(set) var isRequesting: Bool = false
    public private(set) var isFinished: Bool = false

    // MARK: - Init

    public init(
        locationService: LocationPermissionService,
        notificationService: NotificationPermissionService,
        onCompleted: (@MainActor () -> Void)? = nil
    ) {
        self.locationService = locationService
        self.notificationService = notificationService
        self.onCompleted = onCompleted
    }

    // MARK: - Lifecycle

    /// Reads both current statuses and advances past any step that is
    /// already satisfied. Called by the view on first appearance.
    public func start() async {
        locationStatus = await locationService.currentStatus()
        notificationStatus = await notificationService.currentStatus()

        if locationStatus.isSatisfied {
            advancePastLocationIfNeeded()
        }
    }

    // MARK: - Derived

    public var progressFraction: Double {
        Double(currentStep.rawValue + 1) / Double(Step.total)
    }

    public var currentStatus: PermissionStatus {
        switch currentStep {
        case .location:      return locationStatus
        case .notifications: return notificationStatus
        }
    }

    public enum PrimaryAction: Equatable, Sendable {
        case request
        case openSettings
    }

    public var primaryAction: PrimaryAction {
        currentStatus.canRequest ? .request : .openSettings
    }

    // MARK: - Intents

    public func primaryTapped() async {
        switch primaryAction {
        case .request:      await requestCurrent()
        case .openSettings: openSystemSettings()
        }
    }

    public func skipTapped() {
        advanceOrFinish()
    }

    // MARK: - Requests

    private func requestCurrent() async {
        isRequesting = true
        defer { isRequesting = false }

        switch currentStep {
        case .location:
            locationStatus = await locationService.requestWhenInUse()
        case .notifications:
            notificationStatus = await notificationService.requestAlertsBadgeSound()
        }
        advanceOrFinish()
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
        // We do not auto-advance after deep-linking to Settings — the
        // user may come back after changing the setting. The status will
        // be re-read next time `start()` runs. For now, let them skip
        // manually with the secondary button.
    }

    // MARK: - Step transitions

    private func advanceOrFinish() {
        switch currentStep {
        case .location:
            advancePastLocationIfNeeded(force: true)
        case .notifications:
            finish()
        }
    }

    /// Moves from `.location` to `.notifications` — either because the
    /// user finished the step or because `start()` detected an already
    /// satisfied status. When the notifications step is also already
    /// satisfied the wizard short-circuits straight to `finish()`.
    private func advancePastLocationIfNeeded(force: Bool = false) {
        guard currentStep == .location else { return }
        guard force || locationStatus.isSatisfied else { return }

        if notificationStatus.isSatisfied {
            finish()
            return
        }
        currentStep = .notifications
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        onCompleted?()
    }
}
