import SwiftUI

/// Root view of the GeoMap tab (C59 → C60 → C60 polish v1).
///
/// What's wired
/// ------------
///
/// **C59:**
/// - `LocationsMapView` (UIKit-bridged `MKMapView` with
///   `MKClusterAnnotation` clustering — see file doc).
/// - VM lifecycle (`.task { await viewModel.start() }`) so the
///   live records stream lights up the moment the tab appears.
///
/// **C60 polish v1:**
/// - **Pin without callout** — tap on a pin opens the unified
///   records sheet directly (no intermediate floating bubble).
///   This is the Apple Maps "Photo Walks" / Find My pattern.
/// - **Cluster tap → animated zoom-in**, with a graceful
///   fallback to the records sheet for clusters whose members
///   share GPS coordinates (further zoom can't separate them).
/// - **Full-screen map without nav bar** — the entire safe
///   area belongs to the map. All chrome (action buttons,
///   future mode-switcher) lives as floating overlays, matching
///   Apple Maps' canonical layout.
/// - **Floating action stack (bottom-trailing):**
///     - **Map style** — toggle between standard and hybrid.
///     - **Center on user** — `MKMapView.userLocation`-aware
///       centering, no-ops gracefully when permission isn't
///       granted yet.
///     - **Fit all pins** — re-runs the initial zoom-to-fit
///       camera, scoped to current pins only.
///   Buttons sit above the tab bar via `.safeAreaPadding(.bottom)`
///   so they don't collide with iPhone Home Indicator chrome.
/// - **Unified records sheet** — pin tap and cluster GPS-overlap
///   fallback both drive the same `GeoMapRecordsSheet` via
///   `viewModel.recordsSheetSelection` (Identifiable wrapper
///   over `[Record.id]`), with `List + ChartsRecordRow` plus
///   swipe-to-delete with confirm.
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **C60 polish v1.1** — cluster reassemble bug (members
///   re-folded incorrectly after partial off-screen pan-out)
///   needs a live debug session.
/// - **C61** — Countries mode (overlay polygons + heatmap fill).
/// - **C62** — Country-tap sheet.
/// - **C63 / C64** — StatsOverlay + GeoStatsSheet.
/// - **C65** — Floating Add-coffee CTA, mode-switcher pill,
///   empty state, E3 long-press → "Add coffee here".
/// - **Search** — own future C-checkpoint after C61–C65 ship.
public struct GeoMapTabView: View {

    @State private var viewModel: GeoMapTabViewModel
    private let appCatalogs: AppCatalogs

    /// Map style binding lives here (not in the VM) because it's
    /// pure UI state — VM-tests have no stake in it, and the
    /// representable owns its own coordinator copy via the
    /// `mapStyle` parameter.
    @State private var mapStyle: GeoMapStyle = .standard

    /// Increment-counter trigger for "fit all pins". Each
    /// increment requests one animated `setRegion` to the bounds
    /// of the current pin snapshot. Counter pattern (vs imperative
    /// method on the representable) is the SwiftUI-native way to
    /// poke a `UIViewRepresentable` from outside.
    @State private var recenterTrigger: Int = 0

    /// Same shape for "center on user location".
    @State private var centerOnUserTrigger: Int = 0

    public init(viewModel: GeoMapTabViewModel, appCatalogs: AppCatalogs) {
        self._viewModel = State(initialValue: viewModel)
        self.appCatalogs = appCatalogs
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            // Single-mode rendering for now. C61 will add the
            // Countries `Map { MapPolygon }` branch and C65 the
            // mode switcher pill that toggles between them.
            LocationsMapView(
                pins: viewModel.pins,
                mapStyle: mapStyle,
                recenterTrigger: recenterTrigger,
                centerOnUserTrigger: centerOnUserTrigger,
                onPresentRecord: { id in
                    viewModel.presentRecord(byID: id)
                },
                onPresentClusterRecords: { ids in
                    viewModel.presentRecords(byIDs: ids)
                }
            )
            .ignoresSafeArea()

            bottomActionBar
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.md)
        }
        // C60 polish v1: full-screen map. The standard navbar
        // would split the screen at the top edge and steal real
        // estate for a static title that adds nothing. Hidden via
        // toolbar visibility so the host `NavigationStack`
        // (created in `MainTabView`) doesn't reserve the bar.
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await viewModel.start()
        }
        // Unified records sheet — pin tap (1 record) and cluster
        // GPS-overlap fallback (N records) both drive this. The
        // `Identifiable` wrapper means SwiftUI auto-dismisses on
        // `selection = nil` (e.g. after the VM's
        // `cleanupRecordsSheetIfEmpty` fires) without us flipping
        // a `@State Bool`.
        .sheet(item: $viewModel.recordsSheetSelection) { _ in
            GeoMapRecordsSheet(
                records: viewModel.recordsForCurrentSheet(),
                catalogs: appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                }
            )
        }
    }

    // MARK: - Bottom action bar

    /// Horizontal row of floating round buttons over the map —
    /// same shape and material as the AddRecord map preview
    /// (`LocationDetailMapView.bottomBar`). Map style on the
    /// left (frequency: low — set once and forget), the
    /// camera-centric pair on the right (used often).
    ///
    /// Why round 48×48 `.ultraThinMaterial` circles (not the
    /// earlier capsule)
    /// --------------------------------------------------------
    ///
    /// The user picked the AddRecord pattern as the canonical
    /// look for floating map controls in this app. Keeping both
    /// surfaces visually identical means the user reads the
    /// buttons as "the same kind of thing" wherever they appear.
    /// Apple Maps itself uses round translucent circles for
    /// floating actions (compass, location arrow, 3D tilt) —
    /// the capsule was a one-off departure that didn't earn
    /// its place.
    private var bottomActionBar: some View {
        HStack(spacing: AppSpacing.md) {
            mapStyleButton
            Spacer()
            HStack(spacing: AppSpacing.sm) {
                centerOnUserButton
                fitAllButton
            }
        }
    }

    private var mapStyleButton: some View {
        roundButton(
            symbolName: mapStyle.symbolName,
            accessibilityKey: "geoMap.actions.mapStyle.a11y",
            isEnabled: true
        ) {
            withAnimation(.snappy(duration: 0.20)) {
                mapStyle = (mapStyle == .standard) ? .hybrid : .standard
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .accessibilityValue(Text(mapStyle.localizationKey))
    }

    private var centerOnUserButton: some View {
        roundButton(
            symbolName: "location.fill",
            accessibilityKey: "geoMap.actions.centerOnMe.a11y",
            isEnabled: true
        ) {
            centerOnUserTrigger &+= 1
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private var fitAllButton: some View {
        roundButton(
            symbolName: "scope",
            accessibilityKey: "geoMap.actions.fitAll.a11y",
            isEnabled: !viewModel.pins.isEmpty
        ) {
            recenterTrigger &+= 1
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Round 48×48 `.ultraThinMaterial` circle — exact mirror of
    /// `LocationDetailMapView.roundButton(...)` so the AddRecord
    /// map preview and the GeoMap tab share one visual idiom.
    /// Reproduced here (instead of imported) because the helper
    /// in `LocationDetailMapView` is `private`; consolidation
    /// into the design system (`MapFloatingButton`) is queued as
    /// its own polish step alongside `SwipeableListRow`.
    private func roundButton(
        symbolName: String,
        accessibilityKey: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.app.brandPrimary : Color.app.textTertiary)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityKey)
    }
}
