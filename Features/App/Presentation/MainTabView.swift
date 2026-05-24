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
    /// C68: persistence dependency for `EditProfileSheet`. Threaded
    /// through Home (debug entry on identity-header avatar tap)
    /// pending the final wiring in C69. Will also be used by
    /// Settings (Phase 7) — same instance everywhere.
    let userProfileService: any UserProfileService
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
    /// C74: sign-out moved from `AccountHeader` to Settings → Account.
    /// Threaded through to `SettingsTabView` only — `HomeView` no
    /// longer takes `onSignOut`.
    let onSignOut: () -> Void
    /// C74: delete-account flow lives in Settings → Account. Closure
    /// throws so the UI can surface `AuthError.requiresRecentLogin`
    /// (Apple-required prompt: sign back in, then retry).
    let onDeleteAccount: () async throws -> Void
    /// C77: three user-catalog repos threaded into Settings → My Catalogs.
    /// `HomeViewModel` already observes them for record-row resolution;
    /// Settings adds a second observer per repo (cheap — listeners share
    /// the underlying Firestore snapshot cache).
    let userDrinkTypeRepository: any UserDrinkTypeRepository
    let userDrinkSizeRepository: any UserDrinkSizeRepository
    let userPlaceTypeRepository: any UserPlaceTypeRepository
    /// C79: needed by Settings → About → Export records as CSV.
    /// Same instance every other tab uses; the Settings observer
    /// piggybacks on the cached Firestore snapshot.
    let recordRepository: any RecordRepository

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
        makeCalendarAddRecord: @escaping @MainActor (Date) -> AddRecordViewModel,
        makeGeoMapAddRecord: @escaping @MainActor (AddRecordPrefill?) -> AddRecordViewModel,
        onSignOut: @escaping () -> Void,
        onDeleteAccount: @escaping () async throws -> Void,
        userDrinkTypeRepository: any UserDrinkTypeRepository,
        userDrinkSizeRepository: any UserDrinkSizeRepository,
        userPlaceTypeRepository: any UserPlaceTypeRepository,
        recordRepository: any RecordRepository
    ) {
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
        self.makeCalendarAddRecord = makeCalendarAddRecord
        self.makeGeoMapAddRecord = makeGeoMapAddRecord
        self.onSignOut = onSignOut
        self.onDeleteAccount = onDeleteAccount
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userPlaceTypeRepository = userPlaceTypeRepository
        self.recordRepository = recordRepository
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView(
                viewModel: homeViewModel,
                user: user,
                profile: profile,
                addRecordServices: addRecordServices,
                userProfileService: userProfileService
            )
            .tabItem {
                Label("tab.home.title", app: .tabHome)
            }
            .tag(Tab.home)

            ChartsView(
                viewModel: chartsViewModel,
                entitlementsService: entitlementsService,
                baseCurrencyCode: profile.baseCurrencyCode
            )
                .tabItem {
                    Label("tab.charts.title", app: .tabCharts)
                }
                .tag(Tab.charts)

            CalendarTabView(
                viewModel: calendarViewModel,
                appCatalogs: appCatalogs,
                makeAddRecordViewModel: makeCalendarAddRecord
            )
            .tabItem {
                Label("tab.calendar.title", app: .tabCalendar)
            }
            .tag(Tab.calendar)

            GeoMapTabView(
                viewModel: geoMapViewModel,
                appCatalogs: appCatalogs,
                countryGeometryRepository: countryGeometryRepository,
                makeAddRecord: makeGeoMapAddRecord
            )
                .tabItem {
                    Label("tab.geoMap.title", app: .tabGeoMap)
                }
                .tag(Tab.geoMap)

            SettingsTabView(
                profile: profile,
                userProfileService: userProfileService,
                entitlementsService: entitlementsService,
                onSignOut: onSignOut,
                onDeleteAccount: onDeleteAccount,
                userDrinkTypeRepository: userDrinkTypeRepository,
                userDrinkSizeRepository: userDrinkSizeRepository,
                userPlaceTypeRepository: userPlaceTypeRepository,
                appCatalogs: appCatalogs,
                recordRepository: recordRepository
            )
            .tabItem {
                Label("tab.settings.title", app: .tabSettings)
            }
            .tag(Tab.settings)
        }
        .tint(Color.app.brandPrimary)
    }
}
