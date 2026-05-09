import SwiftUI

/// Top-level view that switches UI based on the router's `RootDestination`.
///
/// Keeps each destination's view model creation local to the branch so
/// VMs are destroyed the instant we leave their destination. Long-lived
/// services are pulled from `ServiceContainer`.
public struct RootView: View {

    @State private var router: AppRouter
    private let container: ServiceContainer
    private let appleCoordinator: SignInWithAppleCoordinator?
    private let googleCoordinator: SignInWithGoogleCoordinator?

    public init(
        container: ServiceContainer,
        router: AppRouter,
        appleCoordinator: SignInWithAppleCoordinator? = nil,
        googleCoordinator: SignInWithGoogleCoordinator? = nil
    ) {
        self.container = container
        self._router = State(initialValue: router)
        self.appleCoordinator = appleCoordinator
        self.googleCoordinator = googleCoordinator
    }

    public var body: some View {
        content
            .task { await router.start() }
            .animation(.easeInOut(duration: 0.25), value: router.destination)
    }

    // MARK: - Destinations

    @ViewBuilder
    private var content: some View {
        switch router.destination {
        case .launching:
            LaunchingView()
                .transition(.opacity)

        case .welcome:
            WelcomeView { _ in
                router.markWelcomeCompleted()
            }
            .transition(.opacity)

        case .authentication:
            AuthFlowView(
                viewModel: AuthFlowViewModel(authService: container.authService),
                appleCoordinator: appleCoordinator,
                googleCoordinator: googleCoordinator
            )
            .transition(.opacity)

        case .profileSetup(let user):
            ProfileSetupView(
                viewModel: ProfileSetupViewModel(
                    userID: user.id,
                    profileService: container.userProfileService,
                    initialDraft: seededDraft(for: user),
                    onCompleted: { profile in
                        router.markProfileCompleted(profile)
                    }
                )
            )
            .transition(.opacity)

        case .permissionsFlow(_, _):
            PermissionsFlowView(
                viewModel: PermissionsFlowViewModel(
                    locationService: container.locationPermissionService,
                    notificationService: container.notificationPermissionService,
                    onCompleted: {
                        router.markPermissionsCompleted()
                    }
                )
            )
            .transition(.opacity)

        case .main(let user, let profile):
            MainTabView(
                homeViewModel: HomeViewModel(
                    userID: user.id,
                    registeredAt: profile.createdAt,
                    recordRepository: container.recordRepository,
                    fxService: container.fxService,
                    appCatalogs: container.appCatalogs,
                    baseCurrencyCode: profile.baseCurrencyCode,
                    userDrinkTypeRepository: container.userDrinkTypeRepository,
                    userDrinkSizeRepository: container.userDrinkSizeRepository,
                    userPlaceTypeRepository: container.userPlaceTypeRepository
                ),
                chartsViewModel: ChartsViewModel(
                    userID: user.id,
                    registeredAt: profile.createdAt,
                    recordRepository: container.recordRepository,
                    userDrinkSizeRepository: container.userDrinkSizeRepository,
                    userDrinkTypeRepository: container.userDrinkTypeRepository,
                    fxService: container.fxService,
                    appCatalogs: container.appCatalogs,
                    preferences: container.chartsPreferences,
                    baseCurrencyCode: profile.baseCurrencyCode
                ),
                calendarViewModel: CalendarTabViewModel(
                    registeredAt: profile.createdAt,
                    recordRepository: container.recordRepository
                ),
                user: user,
                profile: profile,
                addRecordServices: HomeAddRecordServices(
                    geocodingService: container.geocodingService,
                    currentLocationProvider: container.currentLocationProvider,
                    placeSearchService: container.placeSearchService,
                    nearbyPOIService: container.nearbyPOIService,
                    recentPlacesRepository: container.recentPlacesRepository,
                    fallbackCoordinates: HomeFallbackCoordinates.forCountry(profile.countryCode),
                    entitlementsService: container.entitlementsService,
                    photoUploadService: container.photoUploadService
                ),
                entitlementsService: container.entitlementsService,
                onSignOut: {
                    Task { await router.signOut() }
                }
            )
            .transition(.opacity)
        }
    }

    // MARK: - Helpers

    /// Pre-fills the profile wizard with any display name the auth
    /// provider handed us. Google and Apple both populate `displayName`
    /// (Apple only on the very first sign-in, but Firebase persists it
    /// afterwards), so most users never have to type their first name
    /// manually.
    private func seededDraft(for user: AuthUser) -> UserProfileDraft {
        guard let full = user.displayName?.trimmingCharacters(in: .whitespaces),
              !full.isEmpty else {
            return UserProfileDraft()
        }
        let parts = full.split(separator: " ", maxSplits: 1)
        let first = parts.first.map(String.init) ?? ""
        let last = parts.count > 1 ? String(parts[1]) : ""
        return UserProfileDraft(firstName: first, lastName: last)
    }
}
