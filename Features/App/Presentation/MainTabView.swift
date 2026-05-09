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
    let user: AuthUser
    let profile: UserProfile
    let addRecordServices: HomeAddRecordServices
    /// Threaded into `ChartsView` so `RecordsSheet`'s export menu
    /// can lock the PDF row for Free users (C51d).
    let entitlementsService: any EntitlementsService
    let onSignOut: () -> Void

    init(
        homeViewModel: HomeViewModel,
        chartsViewModel: ChartsViewModel,
        user: AuthUser,
        profile: UserProfile,
        addRecordServices: HomeAddRecordServices,
        entitlementsService: any EntitlementsService,
        onSignOut: @escaping () -> Void
    ) {
        self.homeViewModel = homeViewModel
        self.chartsViewModel = chartsViewModel
        self.user = user
        self.profile = profile
        self.addRecordServices = addRecordServices
        self.entitlementsService = entitlementsService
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

            ComingSoonPlaceholderView(
                navigationTitleKey: "tab.calendar.title",
                titleKey: "calendar.placeholder.title",
                descriptionKey: "calendar.placeholder.description",
                icon: .tabCalendar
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
