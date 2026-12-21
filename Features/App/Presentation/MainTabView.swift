import SwiftUI

/// Top-level tab container for the authenticated app.
///
/// All five destinations (Home, Charts, Calendar, GeoMap, Settings)
/// ship a real view as of C73. The Settings tab is a Phase 7 shell
/// in C73 (drill-downs go to `SettingsComingSoonView` placeholders);
/// each section materialises in C74–C79.
///
/// The view models are built in `RootView` and threaded in here.
struct MainTabView: View {

    private enum Tab: Hashable {
        case home, charts, calendar, geoMap, settings
    }

    @State private var selection: Tab = .home

    let homeViewModel: HomeViewModel
    let chartsViewModel: ChartsViewModel
    let calendarViewModel: CalendarTabViewModel
    /// C59: GeoMap tab VM. Replaces the `ComingSoonPlaceholderView`
    /// for the GeoMap tab — Locations mode now ships, Countries +
    /// Stats land in C61–C64.
    let geoMapViewModel: GeoMapTabViewModel
    let user: AuthUser
    let profile: UserProfile
    let addRecordServices: HomeAddRecordServices
    /// Threaded into `ChartsView` so `RecordsSheet`'s export menu
    /// can lock the PDF row for Free users (C51d).
    let entitlementsService: any EntitlementsService
    /// System catalog. Threaded into `CalendarTabView` (C55) so
    /// `ChartsRecordRow` in the day-detail list can resolve drink
    /// type names + SF Symbols.
    let appCatalogs: AppCatalogs
    /// C61: source of country polygons for the GeoMap Countries
    /// mode. Threaded straight through to `GeoMapTabView` because
    /// the load is lazy (first `.task` on Countries mode) — no
    /// reason to instantiate a per-tab view-model wrapper around
    /// it. `Sendable` actor, safe to share across views.
    let countryGeometryRepository: any CountryGeometryRepository
    /// C68: persistence dependency for the merged **C92 `AccountView`**
    /// (formerly `EditProfileSheet`). Threaded through to both Home
    /// (avatar tap → push) and Settings (Account row → drill-down)
    /// — same instance everywhere.
    let userProfileService: any UserProfileService
    /// C105: photo storage for the avatar edit in `AccountView`, threaded
    /// alongside `userProfileService` to the same two surfaces.
    let avatarUploadService: any AvatarUploadService
    /// C102a: auth service + provider credential closures for the guest
    /// upgrade, threaded to both surfaces that push `AccountView` (Home
    /// avatar tap and Settings → Account).
    let guestUpgradeServices: GuestUpgradeServices
    /// C103: analytics consent, threaded to Settings → Preferences so
    /// the user can withdraw or give it after onboarding.
    let analyticsConsent: AnalyticsConsentCoordinator
    /// C138: Settings → "Share in the feed".
    let communitySharing: CommunitySharingCoordinator
    /// C146a: Settings → Feed → Notifications.
    let pushNotifications: PushNotificationsCoordinator
    let communityDetails: CommunityPublicDetails
    /// C141: Home's live feed card and "All posts".
    let liveFeed: LiveFeedViewModel
    let feedService: any FeedService
    /// C55: factory for the AddRecord sheet that the Calendar tab
    /// presents on "Add coffee" tap. Built in `RootView` so it can
    /// capture `homeViewModel.makeAddRecordViewModel(...)` together
    /// with the shared `services` bundle.
    let makeCalendarAddRecord: @MainActor (Date) -> AddRecordViewModel
    /// C62: factory for the AddRecord sheet that the GeoMap tab
    /// presents on the country-detail sheet's "Add coffee in
    /// {Country}" CTA, the Pins-mode floating Add CTA, and the
    /// E3 long-press → "Add coffee here" entry point (C65b/C65c).
    /// Takes an optional `AddRecordPrefill` so callers can hint a
    /// camera anchor: tapped country centroid, long-pressed
    /// coordinate, or `nil` for the profile-country fallback.
    let makeGeoMapAddRecord: @MainActor (AddRecordPrefill?) -> AddRecordViewModel
    /// C101b: factory for the AddRecord form opened in edit mode from
    /// a record's detail sheet. Threaded to all three tabs that can
    /// open that sheet — Charts, Calendar and GeoMap — so editing is
    /// available wherever a record is readable, rather than only where
    /// an add-factory happened to already exist.
    let makeEditRecord: @MainActor (Record) -> AddRecordViewModel
    /// C74: sign-out moved from `AccountHeader` to Settings → Account.
    /// **C92** re-threads it through `HomeView` as well: the merged
    /// `AccountView` (push from Home avatar tap; same destination
    /// from Settings → Account) hosts Sign Out + Delete Account
    /// rows, so both Home and Settings now need these closures.
    let onSignOut: () -> Void
    /// C74: delete-account flow lives in Settings → Account.
    /// **C92** also surfaces it via Home → AccountView (same merged
    /// destination). Closure throws so the UI can surface
    /// `AuthError.requiresRecentLogin` (Apple-required prompt:
    /// sign back in, then retry).
    let onDeleteAccount: () async throws -> Void
    /// C77: three user-catalog repos threaded into Settings → My Catalogs.
    /// `HomeViewModel` already observes them for record-row resolution;
    /// Settings adds a second observer per repo (cheap — listeners share
    /// the underlying Firestore snapshot cache).
    let userDrinkTypeRepository: any UserDrinkTypeRepository
    let userDrinkSizeRepository: any UserDrinkSizeRepository
    let userPlaceTypeRepository: any UserPlaceTypeRepository
    /// C98: shared post-save celebration coordinator. Threaded into
    /// `HomeView` so its in-tab AddRecord factory can wire `onSubmitted`
    /// the same way the Calendar / GeoMap factories already do upstream.
    let saveCelebrationCoordinator: SaveCelebrationCoordinator
    /// 2026-12-20: asked on the first visit to the Map if it never was
    /// (someone who passed the wizard before it had a single button).
    let locationPermission: (any LocationPermissionService)?

    init(
        homeViewModel: HomeViewModel,
        chartsViewModel: ChartsViewModel,
        calendarViewModel: CalendarTabViewModel,
        geoMapViewModel: GeoMapTabViewModel,
        user: AuthUser,
        profile: UserProfile,
        addRecordServices: HomeAddRecordServices,
        entitlementsService: any EntitlementsService,
        appCatalogs: AppCatalogs,
        countryGeometryRepository: any CountryGeometryRepository,
        userProfileService: any UserProfileService,
        avatarUploadService: any AvatarUploadService,
        guestUpgradeServices: GuestUpgradeServices,
        analyticsConsent: AnalyticsConsentCoordinator,
        communitySharing: CommunitySharingCoordinator,
        pushNotifications: PushNotificationsCoordinator,
        communityDetails: CommunityPublicDetails,
        liveFeed: LiveFeedViewModel,
        feedService: any FeedService,
        makeCalendarAddRecord: @escaping @MainActor (Date) -> AddRecordViewModel,
        makeGeoMapAddRecord: @escaping @MainActor (AddRecordPrefill?) -> AddRecordViewModel,
        makeEditRecord: @escaping @MainActor (Record) -> AddRecordViewModel,
        onSignOut: @escaping () -> Void,
        onDeleteAccount: @escaping () async throws -> Void,
        userDrinkTypeRepository: any UserDrinkTypeRepository,
        userDrinkSizeRepository: any UserDrinkSizeRepository,
        userPlaceTypeRepository: any UserPlaceTypeRepository,
        saveCelebrationCoordinator: SaveCelebrationCoordinator,
        locationPermission: (any LocationPermissionService)? = nil
    ) {
        self.locationPermission = locationPermission
        self.homeViewModel = homeViewModel
        self.chartsViewModel = chartsViewModel
        self.calendarViewModel = calendarViewModel
        self.geoMapViewModel = geoMapViewModel
        self.user = user
        self.profile = profile
        self.addRecordServices = addRecordServices
        self.entitlementsService = entitlementsService
        self.appCatalogs = appCatalogs
        self.countryGeometryRepository = countryGeometryRepository
        self.userProfileService = userProfileService
        self.avatarUploadService = avatarUploadService
        self.guestUpgradeServices = guestUpgradeServices
        self.analyticsConsent = analyticsConsent
        self.communitySharing = communitySharing
        self.pushNotifications = pushNotifications
        self.communityDetails = communityDetails
        self.liveFeed = liveFeed
        self.feedService = feedService
        self.makeCalendarAddRecord = makeCalendarAddRecord
        self.makeGeoMapAddRecord = makeGeoMapAddRecord
        self.makeEditRecord = makeEditRecord
        self.onSignOut = onSignOut
        self.onDeleteAccount = onDeleteAccount
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userPlaceTypeRepository = userPlaceTypeRepository
        self.saveCelebrationCoordinator = saveCelebrationCoordinator
    }

    var body: some View {
        let pushRouter = PushRouter.shared
        TabView(selection: $selection) {
            HomeView(
                viewModel: homeViewModel,
                user: user,
                profile: profile,
                addRecordServices: addRecordServices,
                userProfileService: userProfileService,
                avatarUploadService: avatarUploadService,
                guestUpgradeServices: guestUpgradeServices,
                onSignOut: onSignOut,
                onDeleteAccount: onDeleteAccount,
                saveCelebrationCoordinator: saveCelebrationCoordinator,
                community: HomeCommunity(
                    liveFeed: liveFeed,
                    feedService: feedService,
                    sharing: communitySharing,
                    details: communityDetails,
                    catalogs: appCatalogs
                )
            )
            .analyticsScreen(.home)  // C103c
            .tabItem {
                Label("tab.home.title", app: .tabHome)
            }
            .tag(Tab.home)

            ChartsView(
                viewModel: chartsViewModel,
                entitlementsService: entitlementsService,
                baseCurrencyCode: profile.baseCurrencyCode,
                makeEditRecord: makeEditRecord
            )
                .analyticsScreen(.charts)  // C103c
                .tabItem {
                    Label("tab.charts.title", app: .tabCharts)
                }
                .tag(Tab.charts)

            CalendarTabView(
                viewModel: calendarViewModel,
                appCatalogs: appCatalogs,
                makeAddRecordViewModel: makeCalendarAddRecord,
                makeEditRecord: makeEditRecord
            )
            .analyticsScreen(.calendar)  // C103c
            .tabItem {
                Label("tab.calendar.title", app: .tabCalendar)
            }
            .tag(Tab.calendar)

            GeoMapTabView(
                viewModel: geoMapViewModel,
                appCatalogs: appCatalogs,
                countryGeometryRepository: countryGeometryRepository,
                profileCountryCode: profile.countryCode,
                makeAddRecord: makeGeoMapAddRecord,
                makeEditRecord: makeEditRecord
            )
                .analyticsScreen(.map)  // C103c
                .task {
                    guard let locationPermission,
                          await locationPermission.currentStatus() == .notDetermined else { return }
                    _ = await locationPermission.requestWhenInUse()
                }
                .tabItem {
                    Label("tab.geoMap.title", app: .tabGeoMap)
                }
                .tag(Tab.geoMap)

            SettingsTabView(
                profile: profile,
                authUser: user,
                guestUpgradeServices: guestUpgradeServices,
                userProfileService: userProfileService,
                avatarUploadService: avatarUploadService,
                entitlementsService: entitlementsService,
                onSignOut: onSignOut,
                onDeleteAccount: onDeleteAccount,
                userDrinkTypeRepository: userDrinkTypeRepository,
                userDrinkSizeRepository: userDrinkSizeRepository,
                userPlaceTypeRepository: userPlaceTypeRepository,
                appCatalogs: appCatalogs,
                analyticsConsent: analyticsConsent,
                communitySharing: communitySharing,
                pushNotifications: pushNotifications,
                communityDetails: communityDetails
            )
            .analyticsScreen(.settings)  // C103c
            .tabItem {
                Label("tab.settings.title", app: .tabSettings)
            }
            .tag(Tab.settings)
        }
        .tint(Color.app.brandPrimary)
        // 2026-12-20: a tapped push opens its post on Home.
        .onChange(of: pushRouter.pendingPostID, initial: true) { _, postID in
            if postID != nil { selection = .home }
        }
    }
}
