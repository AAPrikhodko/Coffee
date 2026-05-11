import SwiftUI

/// Root view of the GeoMap tab (C59 v1).
///
/// What's wired in C59
/// -------------------
///
/// - `LocationsMapView` (UIKit-bridged `MKMapView` with
///   `MKClusterAnnotation` clustering — see file doc).
/// - VM lifecycle (`.task { await viewModel.start() }`) so the
///   live records stream lights up the moment the tab appears.
/// - Inline navigation title ("GeoMap"), matching the chrome
///   pattern Calendar / Charts settled on in their polish v2 /
///   v4 passes.
///
/// What's deliberately deferred (and to which checkpoint)
/// ------------------------------------------------------
///
/// - **C60** — pin / cluster tap → Apple-Maps-style callout +
///   bottom sheet for the record. E2 camera-badge ships here.
/// - **C61** — Countries mode (overlay polygons + heatmap fill).
/// - **C62** — Country-tap sheet (records grouped by city / CTA
///   for unvisited countries).
/// - **C63** — Floating StatsOverlay + tap → basic GeoStatsSheet.
/// - **C64** — Full GeoStatsSheet (top-5 podiums, first/last sip).
/// - **C65** — Floating Add coffee CTA, mode-switcher pill, empty
///   state, E3 long-press → "Add coffee here", and integration
///   into `MainTabView` replacing `ComingSoonPlaceholderView`
///   for the GeoMap tab.
///
/// In C59 we **do** integrate into `MainTabView` already (it's
/// trivial), but only Locations mode is reachable — there's no
/// mode switcher yet. That's intentional: the user can already
/// see their pins clustered on a real map, which is the single
/// most expensive de-risking step of Phase 6.
public struct GeoMapTabView: View {

    @State private var viewModel: GeoMapTabViewModel

    public init(viewModel: GeoMapTabViewModel) {
        self._viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        NavigationStack {
            // Single-mode rendering for now. C61 will add the
            // Countries `Map { MapPolygon }` branch and C65 the
            // mode switcher pill that toggles between them.
            LocationsMapView(pins: viewModel.pins)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("tab.geoMap.title")
                .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await viewModel.start()
        }
    }
}
