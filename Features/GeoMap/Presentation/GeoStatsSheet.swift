import SwiftUI

/// Unified GeoStats sheet (C64). Replaces the C63 interim
/// `BasicGeoStatsSheet` — same entry point (`StatsOverlayPill`
/// tap → `viewModel.presentStatsSheet()`), richer content.
///
/// Why one sheet instead of basic / full split
/// -------------------------------------------
///
/// The C63 split shipped a `.medium` "basic" sheet that only added
/// the favourite-city row on top of what the floating pill already
/// showed at-a-glance. ROI was thin and a "See full stats" CTA
/// would have been a broken affordance until C64 landed. We folded
/// both into a single `.medium` sheet whose content is itself the
/// "full" GeoStats view: three headline tiles, top-N cities, top-N
/// countries, coverage line.
///
/// Why no donut, no FX-aware spend, no drink breakdown
/// ---------------------------------------------------
///
/// Those belong on the **Charts** tab — interactive analytics is
/// its own product surface (Phase 4). The GeoStats sheet is the
/// **compact, geo-only** companion: where you've been, ranked.
/// Narrative insights ("best coffee by stars in Italy", "most
/// expensive in Argentina") belong on the future Home insights
/// surface — see the `home-insights` debt in `phase-status.md`
/// for the planned scope.
///
/// Why `.medium` only
/// ------------------
///
/// Top-5 cities + top-5 countries + 3 tiles + coverage line is
/// ~13 rows of content. ScrollView absorbs any overflow inside
/// `.medium`; opening up to `.large` would just give the user
/// extra empty space at the bottom. The single detent also means
/// the map below stays comfortably interactive (per the
/// `presentationBackgroundInteraction` modifier) — Apple Maps'
/// canonical "summary card with map under" pattern.
///
/// Why a country drill-down callback
/// ---------------------------------
///
/// Tap on a country row in the leaderboard re-uses the C62
/// `CountryDetailSheet` for "see records in this country". The
/// drill-down callback is propagated up to `GeoMapTabView`, which
/// dismisses this sheet, waits ~350 ms for the system dismiss
/// animation, then presents the country sheet — same chain we use
/// for `presentAddRecord()` so two sheets never overlap.
struct GeoStatsSheet: View {

    /// Live counters for the three headline tiles. Carried
    /// straight from `viewModel.stats` (already computed off the
    /// records-stream tick used by the floating pill).
    let stats: GeoMapStats

    /// Top-N leaderboards. Computed at sheet open (not on every
    /// records-stream emission) by the parent.
    let topLists: GeoMapTopLists

    /// Optional locale override (always passes through `.current`
    /// in production; tests can pin a locale to make snapshots
    /// reproducible).
    let locale: Locale

    /// User taps a country leaderboard row → parent dismisses
    /// this sheet and routes the ISO into the country detail
    /// sheet via the standard `viewModel.presentCountry(iso:)`
    /// path. We deliberately don't drive the routing from inside
    /// this view — sheet-stacking timing belongs in the parent.
    let onCountryTap: (String) -> Void

    /// Done-button handler.
    let onClose: () -> Void

    init(
        stats: GeoMapStats,
        topLists: GeoMapTopLists,
        locale: Locale = .current,
        onCountryTap: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.stats = stats
        self.topLists = topLists
        self.locale = locale
        self.onCountryTap = onCountryTap
        self.onClose = onClose
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    metricTilesRow

                    if !topLists.topCities.isEmpty {
                        topCitiesSection
                    }

                    if !topLists.topCountries.isEmpty {
                        topCountriesSection
                    }

                    coverageRow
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
        // Keep map pan/zoom alive under the sheet — Apple Maps
        // pattern for glance-style detail surfaces.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    // MARK: - Metric tiles

    private var metricTilesRow: some View {
        HStack(spacing: AppSpacing.md) {
            MetricTile(
                symbolName: "cup.and.saucer.fill",
                value: stats.totalCups,
                label: "geoMap.stats.tile.cups.label"
            )
            MetricTile(
                symbolName: "mappin.and.ellipse",
                value: stats.uniqueCities,
                label: "geoMap.stats.tile.cities.label"
            )
            MetricTile(
                symbolName: "globe",
                value: stats.uniqueCountries,
                label: "geoMap.stats.tile.countries.label"
            )
        }
    }

    // MARK: - Top cities

    private var topCitiesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            sectionHeader("geoMap.stats.section.topCities")

            VStack(spacing: 0) {
                ForEach(Array(topLists.topCities.enumerated()), id: \.element.id) { index, city in
                    TopCityRow(entry: city)
                    if index < topLists.topCities.count - 1 {
                        Divider()
                            .background(Color.app.borderSubtle)
                            .padding(.leading, AppSpacing.lg)
                    }
                }
            }
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .clipShape(AppShape.lg)
        }
    }

    // MARK: - Top countries

    private var topCountriesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            sectionHeader("geoMap.stats.section.topCountries")

            VStack(spacing: 0) {
                ForEach(Array(topLists.topCountries.enumerated()), id: \.element.id) { index, country in
                    TopCountryRow(
                        entry: country,
                        locale: locale,
                        onTap: { onCountryTap(country.iso) }
                    )
                    if index < topLists.topCountries.count - 1 {
                        Divider()
                            .background(Color.app.borderSubtle)
                            .padding(.leading, AppSpacing.lg)
                    }
                }
            }
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .clipShape(AppShape.lg)
        }
    }

    // MARK: - Coverage

    /// World-coverage tagline ("4 of 195 countries"). Shown
    /// regardless of whether the user has visited any countries
    /// — at zero, "0 of 195" is honest framing for a fresh
    /// install rather than a hidden control.
    private var coverageRow: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "globe")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)

            Text("geoMap.stats.coverage \(stats.uniqueCountries) \(GeoConstants.totalCountries)")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .monospacedDigit()

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.sm)
    }

    // MARK: - Section header

    private func sectionHeader(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.app.caption1.weight(.semibold))
            .foregroundStyle(Color.app.textSecondary)
            .textCase(.uppercase)
            .padding(.horizontal, AppSpacing.sm)
    }
}

// MARK: - MetricTile

/// One of the three headline-counter tiles. Per D-C64.7 (Q2 from
/// the C63 polish discussion), the caption is **label-only** —
/// "Cups" rather than "73 cups" — so the big number above isn't
/// echoed in small text below. Mirrors Apple Health's Activity
/// summary tiles ("Steps" / "Calories" / "Distance" labels under
/// each metric).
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

// MARK: - TopCityRow

/// One row in the "Top cities" leaderboard. Read-only — there's
/// no `CityDetailSheet` to drill into (that's an open question
/// for future polish; for v1, city rows are pure data).
private struct TopCityRow: View {

    let entry: GeoMapTopLists.TopCityEntry

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            // Flag emoji when we have a country code; otherwise
            // a faded mappin glyph keeps the row visually anchored
            // even for cityless-country edge cases.
            Group {
                if let code = entry.countryCode, let flag = countryFlag(for: code) {
                    Text(flag).font(.system(size: 22))
                } else {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.app.textTertiary)
                        .frame(width: 22)
                }
            }
            .accessibilityHidden(true)

            // City names are user/geocoder data — `Text(verbatim:)`
            // never routes them through the localisation table.
            Text(verbatim: entry.cityName)
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: AppSpacing.sm)

            Text(entry.cups, format: .number)
                .font(.app.headline)
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text("geoMap.stats.row.city.a11y \(entry.cityName) \(entry.cups)")
        )
    }

    private func countryFlag(for code: String) -> String? {
        let trimmed = code.uppercased()
        guard trimmed.count == 2,
              trimmed.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        let base: UInt32 = 127_397
        var scalars = String.UnicodeScalarView()
        for scalar in trimmed.unicodeScalars {
            guard let merged = UnicodeScalar(base + scalar.value) else { return nil }
            scalars.append(merged)
        }
        return String(scalars)
    }
}

// MARK: - TopCountryRow

/// One tappable row in the "Top countries" leaderboard. Tap
/// invokes the parent's drill-down callback which opens the
/// `CountryDetailSheet` (the same one polygon taps in Countries
/// mode use). Chevron affordance + `Button` interaction reads
/// as "this leads somewhere", consistent with iOS list-row
/// disclosure patterns.
private struct TopCountryRow: View {

    let entry: GeoMapTopLists.TopCountryEntry
    let locale: Locale
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.md) {
                Group {
                    if let flag = countryFlag(for: entry.iso) {
                        Text(flag).font(.system(size: 22))
                    } else {
                        Image(systemName: "globe")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color.app.textTertiary)
                            .frame(width: 22)
                    }
                }
                .accessibilityHidden(true)

                Text(displayName)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: AppSpacing.sm)

                Text(entry.cups, format: .number)
                    .font(.app.headline)
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textPrimary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text("geoMap.stats.row.country.a11y \(displayName) \(entry.cups)")
        )
        .accessibilityAddTraits(.isButton)
    }

    /// Localised country name via Foundation. Falls back to the
    /// raw ISO code when Foundation can't resolve it (rare —
    /// our `ISOOverridesCatalog` codes that aren't standard, like
    /// Kosovo "XK", or tiny territories).
    private var displayName: String {
        locale.localizedString(forRegionCode: entry.iso) ?? entry.iso
    }

    private func countryFlag(for code: String) -> String? {
        let trimmed = code.uppercased()
        guard trimmed.count == 2,
              trimmed.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        let base: UInt32 = 127_397
        var scalars = String.UnicodeScalarView()
        for scalar in trimmed.unicodeScalars {
            guard let merged = UnicodeScalar(base + scalar.value) else { return nil }
            scalars.append(merged)
        }
        return String(scalars)
    }
}
