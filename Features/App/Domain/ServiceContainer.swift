import Foundation

/// Dependency-injection root for the whole app.
///
/// A single instance is created once in `CoffeeApp.init` and passed into
/// the `AppRouter` + each feature entry view via SwiftUI's environment.
/// Tests construct a bespoke container with mock services; production
/// uses the designated `live()` factory.
///
/// Services in the container are long-lived singletons — anything that
/// is per-screen (view models, coordinators) is NOT stored here.
@MainActor
public final class ServiceContainer {

    // MARK: - Services

    public let authService: AuthService
    public let userProfileService: UserProfileService
    public let welcomeStore: WelcomeCompletionStore
    public let permissionsStore: PermissionsFlowCompletionStore
    public let locationPermissionService: LocationPermissionService
    public let notificationPermissionService: NotificationPermissionService

    // MARK: - Init

    public init(
        authService: AuthService,
        userProfileService: UserProfileService,
        welcomeStore: WelcomeCompletionStore,
        permissionsStore: PermissionsFlowCompletionStore,
        locationPermissionService: LocationPermissionService,
        notificationPermissionService: NotificationPermissionService
    ) {
        self.authService = authService
        self.userProfileService = userProfileService
        self.welcomeStore = welcomeStore
        self.permissionsStore = permissionsStore
        self.locationPermissionService = locationPermissionService
        self.notificationPermissionService = notificationPermissionService
    }

    // MARK: - Factories

    /// Production wiring. Called once from `CoffeeApp.init` after Firebase
    /// has been configured.
    public static func live() -> ServiceContainer {
        ServiceContainer(
            authService: FirebaseAuthService(),
            userProfileService: UserDefaultsUserProfileService(),
            welcomeStore: UserDefaultsWelcomeCompletionStore(),
            permissionsStore: UserDefaultsPermissionsFlowCompletionStore(),
            locationPermissionService: LiveLocationPermissionService(),
            notificationPermissionService: LiveNotificationPermissionService()
        )
    }

    #if DEBUG
    /// In-memory wiring for SwiftUI previews and debug menus. Every
    /// service is a mock that resets between app launches.
    public static func preview() -> ServiceContainer {
        ServiceContainer(
            authService: AuthServiceMock(),
            userProfileService: UserProfileServiceMock(),
            welcomeStore: InMemoryWelcomeCompletionStore(),
            permissionsStore: InMemoryPermissionsFlowCompletionStore(),
            locationPermissionService: LocationPermissionServiceMock(),
            notificationPermissionService: NotificationPermissionServiceMock()
        )
    }
    #endif
}
