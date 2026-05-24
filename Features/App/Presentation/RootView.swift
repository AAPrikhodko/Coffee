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

    /// C75 — single source of truth for the app's theme. Read here
    /// (so `.preferredColorScheme(_:)` applies to the whole tree —
    /// auth flow, onboarding, main tabs, sheets, alerts) and written
    /// only by `AppearanceDetailView`. Keep the storage key in sync
    /// with `AppTheme.storageKey`.
    @AppStorage(AppTheme.storageKey) private var appThemeRaw: String = AppTheme.system.rawValue
    private var appTheme: AppTheme { AppTheme.resolve(rawValue: appThemeRaw) }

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
            // C75 — apply the user's theme choice to every destination
            // (auth flow, onboarding, main tabs, sheets). `.system`
            // returns nil → SwiftUI falls back to the device-level
            // colour scheme, no override.
            .preferredColorScheme(appTheme.colorScheme)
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
            mainTab(user: user, profile: profile)
                .transition(.opacity)
        }
    }

    // MARK: - Main destination

    /// Builds the post-auth tab container.
    ///
    /// Why a function (vs inline in `content`)
    /// ----------------------------------------
    ///
    /// Three view-models + the `HomeAddRecordServices` bundle + the
    /// `makeCalendarAddRecord` closure all reference each other
    /// (the closure captures `homeVM` and `services`), so they
    /// have to be declared as `let`s in the same lexical scope.
    /// `@ViewBuilder` doesn't accept `let`-then-View bodies — a
    /// plain method does, and returning a single concrete
    /// `MainTabView` keeps the `some View` opaque return type
    /// stable.
    @MainActor
    private func mainTab(user: AuthUser, profile: UserProfile) -> some View {
        let homeVM = HomeViewModel(
            userID: user.id,
            profile: profile,
            recordRepository: container.recordRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository
        )
        let chartsVM = ChartsViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            preferences: container.chartsPreferences,
            baseCurrencyCode: profile.baseCurrencyCode
        )
        let calendarVM = CalendarTabViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository
        )
        let geoMapVM = GeoMapTabViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository
        )
        let services = HomeAddRecordServices(
            geocodingService: container.geocodingService,
            currentLocationProvider: container.currentLocationProvider,
            placeSearchService: container.placeSearchService,
            nearbyPOIService: container.nearbyPOIService,
            recentPlacesRepository: container.recentPlacesRepository,
            fallbackCoordinates: HomeFallbackCoordinates.forCountry(profile.countryCode),
            entitlementsService: container.entitlementsService,
            photoUploadService: container.photoUploadService
        )
        // C55: Calendar's "Add coffee" CTA. We hand `CalendarTabView`
        // a closure rather than the raw factory + services so the
        // call site (`AddRecordView` sheet) can stay one-arg short
        // and we don't widen the view's surface with three more
        // dependencies.
        let makeCalendarAddRecord: @MainActor (Date) -> AddRecordViewModel = { date in
            var draft = AddRecordDraft()
            draft.date = date
            return homeVM.makeAddRecordViewModel(
                services: services,
                initialDraft: draft,
                onSubmitted: nil
            )
        }
        // C62 / C65b / C65c: every "open AddRecord" entry point on
        // the GeoMap tab routes through this single factory. The
        // `AddRecordPrefill?` argument lets the caller hint a useful
        // initial camera anchor:
        //
        // - `nil`      → floating Add CTA in Pins mode (C65b) —
        //   profile-country fallback, same as Home/Calendar.
        // - non-`nil`  → either the country-detail sheet CTA (C62 /
        //   D-C62.7 — coordinates resolved from `CountryGeometry`
        //   bbox-centre in `GeoMapTabView`) or the E3 long-press →
        //   "Add coffee here" flow (C65c — exact press coordinate).
        //
        // The prefill maps onto the AddRecord VM's `fallbackCoordinates`
        // (override path), which becomes the detail-map's initial
        // camera and the place-search region bias. It does **not**
        // seed `draft.place` — the user still picks their actual
        // place via the existing map flow (matches spec L164
        // "страна по умолчанию будет отображаться выбранная" —
        // *displayed*, not *committed*).
        let makeGeoMapAddRecord: @MainActor (AddRecordPrefill?) -> AddRecordViewModel = { prefill in
            homeVM.makeAddRecordViewModel(
                services: services,
                initialDraft: AddRecordDraft(),
                fallbackCoordinatesOverride: prefill?.coordinates,
                onSubmitted: nil
            )
        }
        return MainTabView(
            homeViewModel: homeVM,
            chartsViewModel: chartsVM,
            calendarViewModel: calendarVM,
            geoMapViewModel: geoMapVM,
            user: user,
            profile: profile,
            addRecordServices: services,
            entitlementsService: container.entitlementsService,
            appCatalogs: container.appCatalogs,
            countryGeometryRepository: container.countryGeometryRepository,
            // C68: threaded so `HomeView` → `EditProfileSheet`
            // can persist profile edits without re-importing the
            // full service container into the presentation layer.
            // Phase 7 (Settings) will use the same path.
            userProfileService: container.userProfileService,
            makeCalendarAddRecord: makeCalendarAddRecord,
            makeGeoMapAddRecord: makeGeoMapAddRecord,
            onSignOut: {
                Task { await router.signOut() }
            },
            onDeleteAccount: {
                // C74: throws `AuthError` (notably `requiresRecentLogin`),
                // surfaced by `AccountDetailView` as an alert so the user
                // can sign out and back in, then retry.
                try await router.deleteAccount()
            },
            // C77: pulled straight from the container — same instances
            // already used by HomeViewModel / AddRecord pickers, so the
            // Settings observer re-uses the cached Firestore snapshot.
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository,
            // C79: same record repo every other tab observes —
            // Settings → About → Export taps it for the live row
            // count + the one-shot all-records snapshot at share
            // time. Snapshot cache makes the second listener free.
            recordRepository: container.recordRepository
        )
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
