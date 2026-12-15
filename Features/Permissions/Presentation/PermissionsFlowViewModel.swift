import Foundation
import Observation
import UIKit

/// Coordinates the permissions wizard: location → notifications, plus an
/// analytics-consent step where the law requires one (C103).
///
/// Per step the view model tracks:
/// - `status` — the underlying system state (notDetermined / granted / denied / restricted).
/// - `isRequesting` — true while the system dialog is on screen.
///
/// When `currentStep` advances to a step whose status is already `.granted`
/// (e.g. user approved through Settings in a previous session), the step
/// is skipped automatically — no need to render a card the user cannot
/// meaningfully act on.
///
/// The step list is fixed at construction rather than walked as an enum:
/// the analytics step only exists for users in the EEA and the UK who
/// have not answered yet, so `Step.allCases` is not the sequence anyone
/// actually sees. Everything — progress dots included — reads `steps`.
@MainActor
@Observable
public final class PermissionsFlowViewModel {

    // MARK: - Step

    public enum Step: Int, CaseIterable, Sendable {
        case location = 0
        case notifications = 1
        case analytics = 2

        public var number: Int { rawValue + 1 }
    }

    // MARK: - Dependencies

    private let locationService: LocationPermissionService
    private let notificationService: NotificationPermissionService
    /// `nil` when there is nothing to ask — outside the EEA and the UK,
    /// or for someone who has already answered. The step is then absent
    /// from `steps` entirely rather than present and skipped.
    private let analyticsConsent: AnalyticsConsentCoordinator?
    private let onCompleted: (@MainActor () -> Void)?

    /// The steps this particular run will show, in order.
    public let steps: [Step]

    /// 2026-12-16: off. The app sends no notifications yet (no local
    /// reminders, no push), so asking for them promised nothing. The
    /// step, its copy and tests stay; flip this back once reminders or
    /// the "wants to try your cup" push ship (plan 1.1, notifications).
    public static let asksAboutNotificationsByDefault = false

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
        analyticsConsent: AnalyticsConsentCoordinator? = nil,
        asksAboutNotifications: Bool = PermissionsFlowViewModel.asksAboutNotificationsByDefault,
        onCompleted: (@MainActor () -> Void)? = nil
    ) {
        self.locationService = locationService
        self.notificationService = notificationService
        self.onCompleted = onCompleted

        let asksAboutAnalytics = analyticsConsent?.needsPrompt == true
        self.analyticsConsent = asksAboutAnalytics ? analyticsConsent : nil
        self.steps = [.location]
            + (asksAboutNotifications ? [.notifications] : [])
            + (asksAboutAnalytics ? [.analytics] : [])
    }

    // MARK: - Lifecycle

    /// Reads both current statuses and advances past any step that is
    /// already satisfied. Called by the view on first appearance.
    public func start() async {
        locationStatus = await locationService.currentStatus()
        notificationStatus = await notificationService.currentStatus()

        if let first = steps.first(where: { !isSatisfied($0) }) {
            currentStep = first
        } else {
            finish()
        }
    }

    // MARK: - Derived

    public var progressFraction: Double {
        let position = steps.firstIndex(of: currentStep).map { $0 + 1 } ?? 1
        return Double(position) / Double(steps.count)
    }

    public var currentStatus: PermissionStatus {
        switch currentStep {
        case .location:      return locationStatus
        case .notifications: return notificationStatus
        // Consent is not an OS permission; there is no system state to
        // report back, and the card renders no status line.
        case .analytics:     return .notDetermined
        }
    }

    public enum PrimaryAction: Equatable, Sendable {
        case request
        case openSettings
    }

    public var primaryAction: PrimaryAction {
        // The analytics step never deep-links to Settings: there is
        // nothing there to change, the answer is ours to store.
        if currentStep == .analytics { return .request }
        return currentStatus.canRequest ? .request : .openSettings
    }

    // MARK: - Intents

    public func primaryTapped() async {
        switch primaryAction {
        case .request:      await requestCurrent()
        case .openSettings: openSystemSettings()
        }
    }

    /// Secondary CTA. On the two OS steps this means "ask me later";
    /// on the analytics step it is a decision, and a refusal recorded
    /// here is as final as one made in Settings.
    public func skipTapped() {
        if currentStep == .analytics {
            analyticsConsent?.record(.denied)
        }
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
        case .analytics:
            analyticsConsent?.record(.granted)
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

    /// Walks forward to the next step the user still has something to
    /// do on, or ends the wizard when none is left.
    private func advanceOrFinish() {
        guard let current = steps.firstIndex(of: currentStep) else {
            finish()
            return
        }
        let next = steps[(current + 1)...].first { !isSatisfied($0) }
        if let next {
            currentStep = next
        } else {
            finish()
        }
    }

    /// Whether a step can be passed over without showing its card.
    /// Only the OS steps qualify — a granted permission leaves nothing
    /// to ask. Consent is never auto-satisfied: the step is included
    /// precisely because the answer is missing.
    private func isSatisfied(_ step: Step) -> Bool {
        switch step {
        case .location:      return locationStatus.isSatisfied
        case .notifications: return notificationStatus.isSatisfied
        case .analytics:     return false
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        onCompleted?()
    }
}
