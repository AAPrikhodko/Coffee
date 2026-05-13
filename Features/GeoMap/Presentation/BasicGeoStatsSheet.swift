import SwiftUI

/// Basic GeoStats sheet (C63 — D-C63.1: 1×3 metric tiles + favourite
/// city highlight row, `.medium` detent only).
///
/// What this sheet covers
/// ----------------------
///
/// The four counters from `GeoMapStats`: total cups, unique cities,
/// unique countries, and the favourite city. Same numbers the
/// pill teases at-a-glance, just with proper labels and tile
/// surfaces around them so the user can park on the sheet to
/// read them comfortably.
///
/// **Why no "See full stats" button in this checkpoint** — the
/// full-detail GeoStatsSheet ships in C64 (top-5 countries,
/// top-5 cities, drink-type breakdown, FX-aware totals). Adding
/// a CTA in C63 that opens nothing would be a broken affordance;
/// C64 splices it in here in 1-2 lines as part of its own scope.
///
/// Why `.medium` only (no `.large` ramp)
/// -------------------------------------
///
/// Two-detent sheets force a choice on the user that has no
/// upside here — the basic content is calibrated to fit `.medium`
/// with comfortable spacing, and dragging up wouldn't reveal
/// anything new. C64's full sheet uses `.large` exclusively for
/// the rich content; pinning the basic to `.medium` disambiguates
/// the two surfaces visually.
///
/// Why `.enabled(upThrough: .medium)` background interaction
/// ---------------------------------------------------------
///
/// Lets the user keep panning / zooming the map under the sheet
/// while reading the numbers — Apple Maps' canonical pattern for
/// "look up info, then go back to exploring" workflows.
struct BasicGeoStatsSheet: View {

    let stats: GeoMapStats
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    metricTilesRow

                    if let favorite = stats.favoriteCity {
                        favoriteCityCard(favorite)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.app.background)
            .navigationTitle("geoMap.stats.sheet.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done", action: onClose)
                        .font(.app.bodyEmphasized)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        // Map stays interactive under the sheet — Apple Maps
        // pattern for glance-style detail surfaces.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    // MARK: - Metric tiles

    /// Three side-by-side tiles for the headline counters. We do
    /// **not** wrap in a `Grid` — `HStack` with `frame(maxWidth:
    /// .infinity)` per tile gives us evenly-distributed columns
    /// without `Grid`'s baseline-alignment overhead, and each
    /// tile renders the same glyph + number + caption shape so
    /// no anchor-by-anchor alignment is required.
    private var metricTilesRow: some View {
        HStack(spacing: AppSpacing.md) {
            MetricTile(
                symbolName: "cup.and.saucer.fill",
                value: stats.totalCups,
                label: LocalizedStringKey("geoMap.stats.tile.cups \(stats.totalCups)")
            )
            MetricTile(
                symbolName: "mappin.and.ellipse",
                value: stats.uniqueCities,
                label: LocalizedStringKey("geoMap.stats.tile.cities \(stats.uniqueCities)")
            )
            MetricTile(
                symbolName: "globe",
                value: stats.uniqueCountries,
                label: LocalizedStringKey("geoMap.stats.tile.countries \(stats.uniqueCountries)")
            )
        }
    }

    // MARK: - Favourite city highlight

    /// A wider single-row card under the metric tiles. The
    /// favourite city is conceptually different from the
    /// counters — it's a *string* with a count attached, not a
    /// pure scalar — so it gets its own surface instead of being
    /// shoehorned into a fourth tile that would either truncate
    /// long city names or force extra layout work.
    private func favoriteCityCard(_ favorite: GeoMapStats.FavoriteCity) -> some View {
        HStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "heart.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }

            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("geoMap.stats.favoriteCity")
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)

                // City name is user/geocoder data — verbatim, never
                // routed through `LocalizedStringKey` (we'd otherwise
                // try to look up "Tbilisi" as a translation key).
                Text(verbatim: favorite.cityName)
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text("geoMap.stats.tile.cups \(favorite.cupsCount)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
    }
}

// MARK: - MetricTile

/// One of the three headline-counter tiles in the basic stats
/// sheet. Squared (~equal width × height when laid out in a row)
/// so the three tiles read as a balanced trio, with the icon as
/// the visual anchor and the number as the focal point.
private struct MetricTile: View {

    let symbolName: String
    let value: Int
    let label: LocalizedStringKey

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(systemName: symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(height: 28)

            Text(value, format: .number)
                .font(.system(.title, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            // Plural-aware label ("4 cups" / "1 cup" / Russian
            // few/many/one variations) — same pattern Charts
            // records-badge uses.
            Text(label)
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, AppSpacing.lg)
        .padding(.horizontal, AppSpacing.sm)
        .frame(maxWidth: .infinity)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}
