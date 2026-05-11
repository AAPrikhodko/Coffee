import SwiftUI

/// Root view of the GeoMap tab (C59 → C60).
///
/// What's wired
/// ------------
///
/// **C59:**
/// - `LocationsMapView` (UIKit-bridged `MKMapView` with
///   `MKClusterAnnotation` clustering — see file doc).
/// - VM lifecycle (`.task { await viewModel.start() }`) so the
///   live records stream lights up the moment the tab appears.
/// - Inline navigation title ("GeoMap"), matching the chrome
///   pattern Calendar / Charts settled on in their polish v2 /
///   v4 passes.
///
/// **C60:**
/// - Pin callouts with drink display name + place line + Apple
///   `detailDisclosure` chevron — `LocationsMapView` builds the
///   pin display strings via `GeoMapPinDisplay.build(...)` so the
///   bridge stays declarative.
/// - Bottom sheet (`RecordDetailSheet`) bound to
///   `viewModel.selectedRecord` — opens on the disclosure tap and
///   surfaces the full record (photo gallery, drink, place,
///   date / price / rating, note) plus a destructive Delete with
///   confirm alert. Live-stream removal closes the sheet by id.
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **C61** — Countries mode (overlay polygons + heatmap fill).
/// - **C62** — Country-tap sheet (records grouped by city / CTA
///   for unvisited countries).
/// - **C63** — Floating StatsOverlay + tap → basic GeoStatsSheet.
/// - **C64** — Full GeoStatsSheet (top-5 podiums, first/last sip).
/// - **C65** — Floating Add coffee CTA, mode-switcher pill,
///   empty state, E3 long-press → "Add coffee here".
public struct GeoMapTabView: View {

    @State private var viewModel: GeoMapTabViewModel
    private let appCatalogs: AppCatalogs

    public init(viewModel: GeoMapTabViewModel, appCatalogs: AppCatalogs) {
        self._viewModel = State(initialValue: viewModel)
        self.appCatalogs = appCatalogs
    }

    public var body: some View {
        NavigationStack {
            // Single-mode rendering for now. C61 will add the
            // Countries `Map { MapPolygon }` branch and C65 the
            // mode switcher pill that toggles between them.
            LocationsMapView(
                displays: pinDisplays,
                onPresentRecord: { id in
                    viewModel.presentRecord(byID: id)
                }
            )
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("tab.geoMap.title")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await viewModel.start()
        }
        // C60: per-record bottom sheet driver. `Identifiable`
        // binding means SwiftUI auto-dismisses when the live
        // stream removes the record id (post-delete or external
        // sync), without us having to flip a `@State Bool`.
        .sheet(item: $viewModel.selectedRecord) { record in
            RecordDetailSheet(
                record: record,
                catalogs: appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                },
                onClose: {
                    viewModel.presentRecord(nil)
                }
            )
        }
    }

    /// Build the presentation projection in one pass over the live
    /// snapshots. O(N · M) at worst (N pins × M custom drinks),
    /// but in practice M is single-digit and N a few thousand —
    /// well under one frame, and recomputed only when SwiftUI
    /// observes a change in `viewModel.records` /
    /// `viewModel.customDrinkTypes`.
    private var pinDisplays: [GeoMapPinDisplay] {
        let records = viewModel.records
        let customs = viewModel.customDrinkTypes
        let recordByID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        return viewModel.pins.map { pin in
            GeoMapPinDisplay.build(
                pin: pin,
                record: recordByID[pin.id],
                catalogs: appCatalogs,
                customDrinkTypes: customs
            )
        }
    }
}
