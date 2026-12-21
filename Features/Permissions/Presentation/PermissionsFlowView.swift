import SwiftUI

/// Permissions wizard: location → notifications, plus analytics consent
/// where the law requires asking (C103).
///
/// Layout mirrors the extended-registration wizard: progress dots top,
/// card body middle, CTAs bottom. Unlike the profile wizard there is no
/// "back" — permissions only move forward (skipping a step is final for
/// this session).
public struct PermissionsFlowView: View {

    @Bindable var viewModel: PermissionsFlowViewModel

    public init(viewModel: PermissionsFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.permissions)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        VStack(spacing: 0) {
            topBar

            content
                .animation(.easeOut(duration: 0.25), value: viewModel.currentStep)
                .animation(.easeOut(duration: 0.2), value: viewModel.currentStatus)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.start() }
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack(alignment: .center) {
            Spacer().frame(width: 44)
            progressDots
            Spacer().frame(width: 44)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.sm)
    }

    private var progressDots: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(viewModel.steps, id: \.rawValue) { step in
                Capsule()
                    .fill(step.rawValue <= viewModel.currentStep.rawValue ? Color.app.brandPrimary : Color.app.borderSubtle)
                    .frame(width: step == viewModel.currentStep ? 24 : 8, height: 8)
                    .animation(.easeOut(duration: 0.2), value: viewModel.currentStep)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Body

    @ViewBuilder
    private var content: some View {
        switch viewModel.currentStep {
        case .location:
            PermissionCard(
                icon: .locationOn,
                tint: Color.app.brandPrimary,
                titleKey: "permissions.location.title",
                descriptionKey: "permissions.location.description",
                bullets: [
                    "permissions.location.bullet.tag",
                    "permissions.location.bullet.map",
                    "permissions.location.bullet.travel"
                ],
                // 2026-12-20: one "Continue" into the system prompt, so
                // the question is always asked (the map needs it); the
                // refusal is the system's "Don't Allow". "Not now" only
                // when iOS already said no and the button opens Settings.
                primaryTitleKey: viewModel.primaryAction == .request ? "common.continue" : primaryTitle,
                secondaryTitleKey: viewModel.primaryAction == .request ? nil : "permissions.action.notNow",
                isRequesting: viewModel.isRequesting,
                statusMessageKey: statusMessage(for: viewModel.locationStatus),
                onPrimary: { Task { await viewModel.primaryTapped() } },
                onSecondary: { viewModel.skipTapped() }
            )
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))

        case .notifications:
            PermissionCard(
                icon: .bell,
                tint: Color.app.brandPrimary,
                titleKey: "permissions.notifications.title",
                descriptionKey: "permissions.notifications.description",
                bullets: [
                    "permissions.notifications.bullet.streak",
                    "permissions.notifications.bullet.digest",
                    "permissions.notifications.bullet.reminders"
                ],
                primaryTitleKey: primaryTitle,
                secondaryTitleKey: "permissions.action.notNow",
                isRequesting: viewModel.isRequesting,
                statusMessageKey: statusMessage(for: viewModel.notificationStatus),
                onPrimary: { Task { await viewModel.primaryTapped() } },
                onSecondary: { viewModel.skipTapped() }
            )
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))

        // C103. Only present for users the GDPR covers — everyone else
        // never sees this card, and their opt-out lives in Settings.
        // Unlike the two steps above there is no system dialog behind
        // the primary button: the tap *is* the consent.
        case .analytics:
            PermissionCard(
                icon: .chartBar,
                tint: Color.app.brandPrimary,
                titleKey: "permissions.analytics.title",
                descriptionKey: "permissions.analytics.description",
                bullets: [
                    "permissions.analytics.bullet.whatWorks",
                    "permissions.analytics.bullet.noRecords",
                    "permissions.analytics.bullet.changeMind"
                ],
                primaryTitleKey: "permissions.analytics.action.allow",
                secondaryTitleKey: "permissions.analytics.action.decline",
                isRequesting: viewModel.isRequesting,
                statusMessageKey: nil,
                onPrimary: { Task { await viewModel.primaryTapped() } },
                onSecondary: { viewModel.skipTapped() }
            )
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))
        }
    }

    // MARK: - Copy helpers

    private var primaryTitle: LocalizedStringKey {
        switch viewModel.primaryAction {
        case .request:      return "permissions.action.allow"
        case .openSettings: return "permissions.action.openSettings"
        }
    }

    private func statusMessage(for status: PermissionStatus) -> LocalizedStringKey? {
        switch status {
        case .notDetermined: return nil
        case .granted:       return "permissions.status.granted"
        case .denied:        return "permissions.status.denied"
        case .restricted:    return "permissions.status.restricted"
        }
    }
}

#if DEBUG
#Preview("Permissions — fresh") {
    PermissionsFlowView(
        viewModel: PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock()
        )
    )
}

#Preview("Permissions — location denied") {
    PermissionsFlowView(
        viewModel: PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(initial: .denied, scenario: .preResolved(.denied)),
            notificationService: NotificationPermissionServiceMock()
        )
    )
}

#Preview("Permissions — with analytics consent") {
    PermissionsFlowView(
        viewModel: PermissionsFlowViewModel(
            locationService: LocationPermissionServiceMock(),
            notificationService: NotificationPermissionServiceMock(),
            analyticsConsent: AnalyticsConsentCoordinator(
                store: InMemoryAnalyticsConsentStore(),
                service: AnalyticsServiceMock(),
                regionCode: "DE"
            )
        )
    )
}
#endif
