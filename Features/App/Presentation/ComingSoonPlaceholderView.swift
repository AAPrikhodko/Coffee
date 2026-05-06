import SwiftUI

/// Branded "Coming soon" screen used by tabs whose phase hasn't shipped
/// yet (Charts / Calendar / GeoMap during Phase 4 kickoff).
///
/// We seat all four destinations in the tab bar from the moment Phase 4
/// starts so the navigation skeleton doesn't morph again when later
/// phases land. Each placeholder renders inside its own
/// `NavigationStack` so the future "real" screen can grow into the
/// same shell without re-plumbing toolbars or large titles.
struct ComingSoonPlaceholderView: View {

    private let navigationTitleKey: LocalizedStringKey
    private let titleKey: LocalizedStringKey
    private let descriptionKey: LocalizedStringKey
    private let icon: AppIcon

    init(
        navigationTitleKey: LocalizedStringKey,
        titleKey: LocalizedStringKey,
        descriptionKey: LocalizedStringKey,
        icon: AppIcon
    ) {
        self.navigationTitleKey = navigationTitleKey
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
        self.icon = icon
    }

    var body: some View {
        NavigationStack {
            EmptyState(
                titleKey,
                description: descriptionKey,
                icon: icon
            )
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle(navigationTitleKey)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#if DEBUG
#Preview {
    ComingSoonPlaceholderView(
        navigationTitleKey: "tab.charts.title",
        titleKey: "charts.placeholder.title",
        descriptionKey: "charts.placeholder.description",
        icon: .tabCharts
    )
}
#endif
