import SwiftUI

/// Top-level tab container for the authenticated app.
///
/// The four planned destinations (Home, Charts, Calendar, GeoMap) are
/// seated from Phase 4 kickoff, even though only Home has shipped UI
/// at this point. Charts / Calendar / GeoMap render
/// `ComingSoonPlaceholderView`s; the moment a phase replaces a
/// placeholder with its real view, no other code needs to change.
///
/// The view models for Home and the AddRecord services are created
/// in `RootView` and passed in here, so we don't widen
/// `MainTabView`'s constructor surface for tabs that don't exist yet.
struct MainTabView: View {

    private enum Tab: Hashable {
        case home, charts, calendar, geoMap
    }

    @State private var selection: Tab = .home

    let homeViewModel: HomeViewModel
    let chartsViewModel: ChartsViewModel
    let calendarViewModel: CalendarTabViewModel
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
    /// C55: factory for the AddRecord sheet that the Calendar tab
    /// presents on "Add coffee" tap. Built in `RootView` so it can
    /// capture `homeViewModel.makeAddRecordViewModel(...)` together
    /// with the shared `services` bundle.
    let makeCalendarAddRecord: @MainActor (Date) -> AddRecordViewModel
    let onSignOut: () -> Void

    init(
        homeViewModel: HomeViewModel,
        chartsViewModel: ChartsViewModel,
        calendarViewModel: CalendarTabViewModel,
        user: AuthUser,
        profile: UserProfile,
        addRecordServices: HomeAddRecordServices,
        entitlementsService: any EntitlementsService,
        appCatalogs: AppCatalogs,
        makeCalendarAddRecord: @escaping @MainActor (Date) -> AddRecordViewModel,
        onSignOut: @escaping () -> Void
    ) {
        self.homeViewModel = homeViewModel
        self.chartsViewModel = chartsViewModel
        self.calendarViewModel = calendarViewModel
        self.user = user
        self.profile = profile
        self.addRecordServices = addRecordServices
        self.entitlementsService = entitlementsService
        self.appCatalogs = appCatalogs
        self.makeCalendarAddRecord = makeCalendarAddRecord
        self.onSignOut = onSignOut
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView(
                viewModel: homeViewModel,
                user: user,
                profile: profile,
                addRecordServices: addRecordServices,
                onSignOut: onSignOut
            )
            .tabItem {
                Label("tab.home.title", app: .tabHome)
            }
            .tag(Tab.home)

            ChartsView(
                viewModel: chartsViewModel,
                entitlementsService: entitlementsService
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

            ComingSoonPlaceholderView(
                navigationTitleKey: "tab.geoMap.title",
                titleKey: "geoMap.placeholder.title",
                descriptionKey: "geoMap.placeholder.description",
                icon: .tabGeoMap
            )
            .tabItem {
                Label("tab.geoMap.title", app: .tabGeoMap)
            }
            .tag(Tab.geoMap)
        }
        .tint(Color.app.brandPrimary)
    }
}
