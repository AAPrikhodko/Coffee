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
    public let catalogService: CatalogService
    /// Catalogs loaded once at container construction. Stored eagerly so
    /// every screen sees the same instance and never has to handle a
    /// `nil`/loading state — bundled JSON is fast and any failure means
    /// a broken build that should crash on startup.
    public let appCatalogs: AppCatalogs
    public let geocodingService: Location.GeocodingService
    public let currentLocationProvider: Location.CurrentLocationProvider
    public let placeSearchService: Location.PlaceSearchService
    /// Nearby points-of-interest lookup (Phase 3.5 / C38). Drives the
    /// "Places-first" annotation layer on the detail map — cafés and
    /// bakeries around the current viewport. Live impl wraps
    /// `MKLocalPointsOfInterestRequest`; previews use the in-memory
    /// mock so the map renders fixtures without hitting MapKit.
    public let nearbyPOIService: Location.NearbyPOIService
    /// Last-N visited places (Phase 3.5 / C38). Live binding listens
    /// to `/users/{uid}/recentPlaces/`; previews/tests use the
    /// in-memory mock. Mirrored across devices so the user's
    /// "recent" suggestions follow them.
    public let recentPlacesRepository: Location.RecentPlacesRepository
    public let recordRepository: RecordRepository
    public let fxService: FXService
    /// User-created drink types (Phase 3 / C32). Live snapshot
    /// listener under `/users/{uid}/drinkTypes/`. Acts as the single
    /// source of truth for both the AddRecord picker and the Home
    /// recent-activity row's drink resolution.
    public let userDrinkTypeRepository: UserDrinkTypeRepository
    /// User-created drink sizes (Phase 3 / C33). Live snapshot
    /// listener under `/users/{uid}/drinkSizes/`. Same role as
    /// `userDrinkTypeRepository` — single source of truth for the
    /// AddRecord size picker and Home record-row resolution.
    public let userDrinkSizeRepository: UserDrinkSizeRepository
    /// User-created place types (Phase 3 / C34). Live snapshot
    /// listener under `/users/{uid}/placeTypes/`. Same role as the
    /// drink-type / drink-size repositories — single source of
    /// truth for the AddRecord place-type picker and any future
    /// surface that needs to render custom places (calendar row,
    /// charts breakdown, etc.).
    public let userPlaceTypeRepository: UserPlaceTypeRepository
    /// Free/Premium decision seam (Phase 3 / C35). Stateless today —
    /// hard-codes the `3/3/3` cap on custom entities. C35.x will
    /// swap this for a StoreKit-backed implementation; the call
    /// sites (picker counter, AddRecord gate, PaywallSheet) won't
    /// have to change.
    public let entitlementsService: EntitlementsService
    /// Photo upload pipeline (Phase 3 / C36). Live binding writes to
    /// Firebase Storage at `/users/{uid}/records/{recordID}/photo_n.jpg`;
    /// preview/test bindings use the in-memory mock so previews show
    /// thumbnails without touching the network.
    public let photoUploadService: PhotoUploadService
    /// Profile photo uploads (C105). Same Storage service as record
    /// photos, under `/users/{uid}/avatar/`.
    public let avatarUploadService: any AvatarUploadService
    /// Charts UI preferences blob (Phase 4 / C42). Persists the
    /// user's last period / measure / groupBy / chartType /
    /// activeFilters across launches. Live binding reads/writes a
    /// single JSON key in `UserDefaults`; preview/test bindings
    /// keep state in-memory.
    public let chartsPreferences: ChartsPreferences
    /// Country polygon source for the Phase 6 GeoMap Countries
    /// mode (C61). Live binding lazy-loads the bundled Natural
    /// Earth 110m GeoJSON the first time the Countries mode is
    /// opened; preview / test wiring use an in-memory empty
    /// repository (Countries view degrades to "no polygons" copy,
    /// which is the desirable preview state).
    public let countryGeometryRepository: CountryGeometryRepository
    /// Achievement-unlock celebration memory (Phase 8 / C85). Per-user
    /// `Set<String>` of `AchievementID.rawValue` that this device has
    /// already shown the celebration overlay for. Lives in `UserDefaults`
    /// in production, in-memory in tests / previews. See
    /// `UnlockEventStore.swift` for the diff-vs-bootstrap state machine
    /// and the rationale for keeping this device-local instead of
    /// Firestore-backed for v1.
    public let unlockEventStore: UnlockEventStore
    /// Save-celebration memory (Phase 8.5 / C98). Per-user `Set<String>`
    /// of `SaveMilestone.stableID` values that have been celebrated on
    /// this device, plus the rotating index that drives toast copy
    /// variety. Same UD-backed-in-prod / in-memory-in-preview pattern
    /// as `unlockEventStore`. See `SaveMilestoneStore.swift`.
    public let saveMilestoneStore: SaveMilestoneStore
    /// Guest-upgrade prompt bookkeeping (C102b). How many times this
    /// install has asked a guest to save their records, and when it last
    /// did. Device-local for the same reason as the two stores above, and
    /// with an extra one: a guest has no account to sync it to.
    public let guestUpgradePromptStore: GuestUpgradePromptStore
    /// Analytics consent (Phase 9 / C103). Owns both the stored answer
    /// and the vendor switch, so no other type has to hold the pair.
    /// Read during `CoffeeApp.init` to decide whether Firebase Analytics
    /// starts collecting at all — see `AnalyticsConsent.swift` for why
    /// that differs by region.
    public let analyticsConsent: AnalyticsConsentCoordinator
    /// Event sink (C103c). Shares the Firebase instance the consent
    /// coordinator toggles; `authService` is already wrapped in
    /// `AnalyticsTrackingAuthService` by `live()`.
    public let analytics: AnalyticsService
    /// C137 / C138: community membership, feed and the one-time
    /// "Share in the feed?" answer. Default to in-memory doubles so
    /// previews and tests need no Firebase.
    public let communityService: any CommunityService
    public let feedService: any FeedService
    public let communitySharingStore: any CommunitySharingDecisionStore
    /// C146a: "Want to try" pushes.
    public let pushDevices: any PushDeviceService
    public let pushPreferences: any PushPreferenceStore
    /// "A new version is out": the announcement and what was shown.
    public let appUpdateService: any AppUpdateService
    public let appUpdateHistoryStore: any AppUpdateHistoryStore

    // MARK: - Init

    public init(
        authService: AuthService,
        userProfileService: UserProfileService,
        welcomeStore: WelcomeCompletionStore,
        permissionsStore: PermissionsFlowCompletionStore,
        locationPermissionService: LocationPermissionService,
        notificationPermissionService: NotificationPermissionService,
        catalogService: CatalogService,
        appCatalogs: AppCatalogs,
        geocodingService: Location.GeocodingService,
        currentLocationProvider: Location.CurrentLocationProvider,
        placeSearchService: Location.PlaceSearchService,
        nearbyPOIService: Location.NearbyPOIService,
        recentPlacesRepository: Location.RecentPlacesRepository,
        recordRepository: RecordRepository,
        fxService: FXService,
        userDrinkTypeRepository: UserDrinkTypeRepository,
        userDrinkSizeRepository: UserDrinkSizeRepository,
        userPlaceTypeRepository: UserPlaceTypeRepository,
        entitlementsService: EntitlementsService,
        photoUploadService: any PhotoUploadService & AvatarUploadService,
        chartsPreferences: ChartsPreferences,
        countryGeometryRepository: CountryGeometryRepository,
        unlockEventStore: UnlockEventStore,
        saveMilestoneStore: SaveMilestoneStore,
        guestUpgradePromptStore: GuestUpgradePromptStore,
        analyticsConsent: AnalyticsConsentCoordinator,
        analytics: AnalyticsService = NoopAnalyticsService(),
        communityService: any CommunityService = CommunityServiceMock(),
        feedService: any FeedService = FeedServiceMock(),
        communitySharingStore: any CommunitySharingDecisionStore = InMemoryCommunitySharingDecisionStore(),
        pushDevices: any PushDeviceService = PushDeviceServiceMock(),
        pushPreferences: any PushPreferenceStore = InMemoryPushPreferenceStore(),
        appUpdateService: any AppUpdateService = AppUpdateServiceMock(),
        appUpdateHistoryStore: any AppUpdateHistoryStore = UserDefaultsAppUpdateHistoryStore()
    ) {
        self.authService = authService
        self.userProfileService = userProfileService
        self.welcomeStore = welcomeStore
        self.permissionsStore = permissionsStore
        self.locationPermissionService = locationPermissionService
        self.notificationPermissionService = notificationPermissionService
        self.catalogService = catalogService
        self.appCatalogs = appCatalogs
        self.geocodingService = geocodingService
        self.currentLocationProvider = currentLocationProvider
        self.placeSearchService = placeSearchService
        self.nearbyPOIService = nearbyPOIService
        self.recentPlacesRepository = recentPlacesRepository
        self.recordRepository = recordRepository
        self.fxService = fxService
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userPlaceTypeRepository = userPlaceTypeRepository
        self.entitlementsService = entitlementsService
        self.photoUploadService = photoUploadService
        self.avatarUploadService = photoUploadService
        self.chartsPreferences = chartsPreferences
        self.countryGeometryRepository = countryGeometryRepository
        self.unlockEventStore = unlockEventStore
        self.saveMilestoneStore = saveMilestoneStore
        self.guestUpgradePromptStore = guestUpgradePromptStore
        self.analyticsConsent = analyticsConsent
        self.analytics = analytics
        self.communityService = communityService
        self.feedService = feedService
        self.communitySharingStore = communitySharingStore
        self.pushDevices = pushDevices
        self.pushPreferences = pushPreferences
        self.appUpdateService = appUpdateService
        self.appUpdateHistoryStore = appUpdateHistoryStore
    }

    // MARK: - Factories

    /// Production wiring. Called once from `CoffeeApp.init` after Firebase
    /// has been configured. Loads bundled catalogs synchronously and
    /// crashes the app if the JSON is missing or malformed — that is
    /// a build-time error we want to surface immediately, not a runtime
    /// state to recover from.
    public static func live() -> ServiceContainer {
        let catalogService = BundledCatalogService()
        let appCatalogs: AppCatalogs
        do {
            appCatalogs = try catalogService.load()
        } catch {
            fatalError("Failed to load bundled catalogs: \(error)")
        }
        let locationPermissionService = LiveLocationPermissionService()
        let analytics = FirebaseAnalyticsService()
        return ServiceContainer(
            authService: AnalyticsTrackingAuthService(
                base: FirebaseAuthService(),
                analytics: analytics
            ),
            userProfileService: FirestoreUserProfileService(),
            welcomeStore: UserDefaultsWelcomeCompletionStore(),
            permissionsStore: UserDefaultsPermissionsFlowCompletionStore(),
            locationPermissionService: locationPermissionService,
            notificationPermissionService: LiveNotificationPermissionService(),
            catalogService: catalogService,
            appCatalogs: appCatalogs,
            geocodingService: Location.LiveGeocodingService(),
            currentLocationProvider: Location.LiveCurrentLocationProvider(
                permissionService: locationPermissionService
            ),
            placeSearchService: Location.LiveSearchCompleterService(),
            nearbyPOIService: Location.LiveNearbyPOIService(),
            recentPlacesRepository: FirestoreRecentPlacesRepository(),
            recordRepository: FirestoreRecordRepository(),
            // C89.5: FX moved to a client-side fetch from
            // `@fawazahmed0/currency-api` via jsDelivr CDN, sidestepping
            // the Blaze requirement that blocked the C89 Cloud Function
            // deploy. The Firestore-backed implementation was deleted
            // once Blaze landed and nothing wrote `/fx/{date}` any more.
            fxService: RemoteFXService(),
            userDrinkTypeRepository: FirestoreUserDrinkTypeRepository(),
            userDrinkSizeRepository: FirestoreUserDrinkSizeRepository(),
            userPlaceTypeRepository: FirestoreUserPlaceTypeRepository(),
            // Production stays Free for every user until StoreKit
            // lands in C35.x — the App Store build always exercises
            // the real paywall path. Locally in DEBUG we override to
            // Premium so we can develop / smoke-test Premium-only
            // features (Phase 4 PDF export → C51, future periods
            // overlay) end-to-end without manually toggling DI for
            // every iteration. The flip is gated on `#if DEBUG`
            // alone so a Release build can never ship with the
            // override accidentally enabled.
            entitlementsService: Self.developmentEntitlementsService(),
            photoUploadService: LiveStoragePhotoUploadService(),
            chartsPreferences: UserDefaultsChartsPreferences(),
            countryGeometryRepository: NaturalEarthCountryRepository(),
            unlockEventStore: UserDefaultsUnlockEventStore(),
            saveMilestoneStore: UserDefaultsSaveMilestoneStore(),
            guestUpgradePromptStore: UserDefaultsGuestUpgradePromptStore(),
            analyticsConsent: AnalyticsConsentCoordinator(
                store: UserDefaultsAnalyticsConsentStore(),
                service: analytics
            ),
            analytics: analytics,
            communityService: FirestoreCommunityService(),
            feedService: FirestoreFeedService(),
            communitySharingStore: UserDefaultsCommunitySharingDecisionStore(),
            pushDevices: FirebasePushDeviceService(),
            pushPreferences: UserDefaultsPushPreferenceStore(),
            appUpdateService: RemoteConfigAppUpdateService()
        )
    }

    /// Returns the entitlements implementation used by the live
    /// container. DEBUG builds get `DebugOverrideEntitlementsService`
    /// — a thin proxy that forwards to either `Launch` or `Premium`
    /// based on a `UserDefaults`-backed toggle in
    /// `Settings → Developer → Force Premium` (defaults to `false`, so
    /// DEBUG matches the shipping limits). Release builds use `LaunchEntitlementsService`
    /// (1.0 ships without purchases) until the StoreKit-backed
    /// implementation lands with Pro in 1.1.
    private static func developmentEntitlementsService() -> any EntitlementsService {
        #if DEBUG
        return DebugOverrideEntitlementsService()
        #else
        return LaunchEntitlementsService()
        #endif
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
            notificationPermissionService: NotificationPermissionServiceMock(),
            catalogService: CatalogServiceMock(),
            appCatalogs: .preview,
            geocodingService: Location.GeocodingServiceMock(),
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            placeSearchService: Location.PlaceSearchServiceMock(),
            nearbyPOIService: Location.NearbyPOIServiceMock(),
            recentPlacesRepository: Location.InMemoryRecentPlacesRepository(),
            recordRepository: RecordRepositoryMock(),
            fxService: FXServiceMock(snapshots: ["2026-04-26": .fixture()]),
            userDrinkTypeRepository: InMemoryUserDrinkTypeRepository(),
            userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
            userPlaceTypeRepository: InMemoryUserPlaceTypeRepository(),
            entitlementsService: FreeEntitlementsService(),
            photoUploadService: PhotoUploadServiceMock(),
            chartsPreferences: InMemoryChartsPreferences(),
            countryGeometryRepository: InMemoryCountryGeometryRepository(),
            unlockEventStore: InMemoryUnlockEventStore(),
            saveMilestoneStore: InMemorySaveMilestoneStore(),
            guestUpgradePromptStore: InMemoryGuestUpgradePromptStore(),
            analyticsConsent: AnalyticsConsentCoordinator(
                store: InMemoryAnalyticsConsentStore(),
                service: AnalyticsServiceMock()
            )
        )
    }
    #endif
}
