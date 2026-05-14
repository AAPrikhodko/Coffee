import SwiftUI

/// Unified GeoStats sheet (C64 + C64 polish v1).
///
/// C64 polish v1 — what changed and why
/// ------------------------------------
///
/// The C64-baseline sheet shipped three always-on metric tiles
/// (cups · cities · countries) with both leaderboards permanently
/// expanded below. Manual smoke surfaced two issues:
///
/// 1. **Three tiles compete for attention.** "Cups" is a totals-only
///    counter without a meaningful top-list of its own (top by
///    cups *is* top countries / top cities, framed differently).
///    The tile begged a drill-down it couldn't honestly deliver.
///
/// 2. **Both leaderboards always visible** felt dense for a
///    `.medium` sheet that's supposed to read at a glance. The
///    user described it as "too complex" — a recurring theme in
///    the C63→C64 conversation.
///
/// Polish v1 retunes the sheet around a **narrative-first** layout:
///
/// - **Hero phrase at top** — single sentence ("You've visited
///   N countries, M cities and drunk K cups of coffee!") with
///   `monospacedDigit` numbers and `.contentTransition(.numericText)`
///   so the counts roll on first appearance and on live updates.
///   Carries the at-a-glance answer to "where have I been?" before
///   the user has to interact with anything.
///
/// - **Two toggle tiles** — Cities (`building.2`, mirrors the
///   Charts donut glyph for the same dimension) and Countries
///   (`globe`). Cups is removed as a tile (its number lives in the
///   hero phrase). Tap a tile → it becomes the active "lens" with
///   brand-tinted background + stroke; the corresponding leaderboard
///   slides into view below. Tap again → collapses back to the
///   "phrase only" rest state. Mutual-exclusive (one active at a
///   time) so the sheet never grows beyond the `.medium` budget.
///
/// - **Hint copy under the tiles** — secondary caption "Tap a
///   metric to see top stats" — explicit affordance because the
///   tiles look like static stat cards in their resting state.
///
/// - **Medals on top-3 entries** (`🥇 🥈 🥉`) followed by greyed-
///   out rank text (`4.` `5.`) for the rest. Adds passport-style
///   warmth to what would otherwise be a flat list.
///
/// - **Coverage line ("X of 195 countries")** is now scoped to
///   the Countries lens. It's a country-shaped fact, not a global
///   footer — showing it under cities or in the empty rest state
///   read as misplaced.
///
/// - **Country drill-down REMOVED.** The leaderboard rows are
///   pure-info now, not buttons. Tapping a country in this sheet
///   used to dismiss → wait 350 ms → present `CountryDetailSheet`,
///   which competed with the existing polygon-tap entry point in
///   Countries mode for the same destination. The user pruned
///   this as redundant noise; `presentCountryFromStats(iso:)`
///   was deleted from `GeoMapTabView` accordingly.
///
/// Why not always-on default selection
/// -----------------------------------
///
/// The sheet opens with **no metric active** — pure phrase + tiles
/// + hint. Defaulting one tile open ("Countries seems most
/// interesting") would force every user past a list they may not
/// have asked for. The empty rest state takes < 1 s to read, then
/// the user picks the lens they care about — fewer pixels, more
/// agency.
///
/// What's deliberately deferred
/// ----------------------------
///
/// - Drink-type breakdown / FX-aware spend → Charts tab.
/// - Narrative insights ("best by stars in Italy") → Home
///   insights surface (`home-insights` debt).
/// - City drill-down → no `CityDetailSheet` exists; city rows
///   are read-only data. Could land in a future C-checkpoint.
/// - Per-noun plural correctness for the hero phrase at exact-1
///   counts ("1 countries" / "1 стран") → tracked in the
///   `home-insights` polish window; for v1 the genitive plural
///   reads naturally for the realistic ≥2 case.
struct GeoStatsSheet: View {

    /// Live counters — drives the hero phrase numbers.
    let stats: GeoMapStats

    /// Top-N leaderboards. Computed by the parent at sheet open.
    let topLists: GeoMapTopLists

    /// Locale for country-name resolution. `.current` in
    /// production; tests pin a locale for reproducibility.
    let locale: Locale

    /// Done-button handler. The only callback the sheet needs
    /// after C64 polish v1 — country drill-down was removed.
    let onClose: () -> Void

    init(
        stats: GeoMapStats,
        topLists: GeoMapTopLists,
        locale: Locale = .current,
        onClose: @escaping () -> Void
    ) {
        self.stats = stats
        self.topLists = topLists
        self.locale = locale
        self.onClose = onClose
    }

    // MARK: - Lens selection

    /// Which leaderboard, if any, the user has expanded. `nil`
    /// is the rest state (just hero phrase + tiles + hint).
    private enum ActiveMetric: Hashable {
        case cities
        case countries
    }

    @State private var activeMetric: ActiveMetric?

    // MARK: - Count-up display values

    /// Mirrors `stats.uniqueCountries` but updated inside
    /// `withAnimation` so the rendered Text rolls smoothly via
    /// `.contentTransition(.numericText)`. Starts at 0 on mount
    /// → animates to `stats.uniqueCountries` in `.task`.
    @State private var displayedCountries: Int = 0
    @State private var displayedCities: Int = 0
    @State private var displayedCups: Int = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    heroPhrase

                    tilesRow

                    hintCopy

                    if let active = activeMetric {
                        topList(for: active)
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: .top)
                                        .combined(with: .opacity),
                                    removal: .opacity
                                )
                            )
                    }

                    if activeMetric == .countries {
                        coverageRow
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        // Count-up on first appearance. `.task` runs once after
        // mount; the small initial delay lets the sheet finish
        // its slide-in transition so the number-roll reads as a
        // separate beat (not lost inside the sheet animation).
        .task {
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.snappy(duration: 0.55)) {
                displayedCountries = stats.uniqueCountries
                displayedCities = stats.uniqueCities
                displayedCups = stats.totalCups
            }
        }
        // Rolling updates if the underlying stats change while
        // the sheet is open (e.g. AddRecord finished from another
        // tab and the records-stream tick reached us). Faster
        // animation than the first-mount one — these are tiny
        // delta steps, not 0→N rolls.
        .onChange(of: stats.uniqueCountries) { _, newValue in
            withAnimation(.snappy(duration: 0.25)) { displayedCountries = newValue }
        }
        .onChange(of: stats.uniqueCities) { _, newValue in
            withAnimation(.snappy(duration: 0.25)) { displayedCities = newValue }
        }
        .onChange(of: stats.totalCups) { _, newValue in
            withAnimation(.snappy(duration: 0.25)) { displayedCups = newValue }
        }
    }

    // MARK: - Hero phrase

    /// Headline copy with three rolling numbers. `.numericText()`
    /// makes SwiftUI animate the substring transitions when the
    /// `displayedX` state changes inside `withAnimation`. The
    /// phrase template lives in `Localizable.xcstrings` —
    /// per-noun pluralisation is genitive-leaning Russian + plain
    /// English plural; correct for the realistic ≥2 case (see the
    /// type-level comment for the v1 trade-off).
    private var heroPhrase: some View {
        Text(
            "geoMap.stats.hero.phrase \(displayedCountries) \(displayedCities) \(displayedCups)"
        )
        .font(.system(.title3, design: .rounded).weight(.semibold))
        .foregroundStyle(Color.app.textPrimary)
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .contentTransition(.numericText())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text("geoMap.stats.overlay.a11y \(displayedCups) \(displayedCities) \(displayedCountries)")
        )
    }

    // MARK: - Tiles row

    private var tilesRow: some View {
        HStack(spacing: AppSpacing.md) {
            ToggleTile(
                symbolName: "building.2",
                value: displayedCities,
                label: "geoMap.stats.tile.cities.label",
                isActive: activeMetric == .cities,
                action: { toggle(.cities) }
            )
            ToggleTile(
                symbolName: "globe",
                value: displayedCountries,
                label: "geoMap.stats.tile.countries.label",
                isActive: activeMetric == .countries,
                action: { toggle(.countries) }
            )
        }
    }

    private func toggle(_ metric: ActiveMetric) {
        withAnimation(.snappy(duration: 0.22)) {
            activeMetric = activeMetric == metric ? nil : metric
        }
    }

    // MARK: - Hint copy

    private var hintCopy: some View {
        Text("geoMap.stats.hint.tapToSeeTop")
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, -AppSpacing.xs)
    }

    // MARK: - Top-list reveal

    @ViewBuilder
    private func topList(for metric: ActiveMetric) -> some View {
        switch metric {
        case .cities:
            if topLists.topCities.isEmpty {
                emptyLeaderboard(messageKey: "geoMap.stats.empty.cities")
            } else {
                groupedCard {
                    ForEach(Array(topLists.topCities.enumerated()), id: \.element.id) { index, city in
                        TopCityRow(rank: index, entry: city)
                        if index < topLists.topCities.count - 1 {
                            rowDivider
                        }
                    }
                }
            }

        case .countries:
            if topLists.topCountries.isEmpty {
                emptyLeaderboard(messageKey: "geoMap.stats.empty.countries")
            } else {
                groupedCard {
                    ForEach(Array(topLists.topCountries.enumerated()), id: \.element.id) { index, country in
                        TopCountryRow(rank: index, entry: country, locale: locale)
                        if index < topLists.topCountries.count - 1 {
                            rowDivider
                        }
                    }
                }
            }
        }
    }

    private func groupedCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .clipShape(AppShape.lg)
    }

    private var rowDivider: some View {
        Divider()
            .background(Color.app.borderSubtle)
            .padding(.leading, AppSpacing.lg + 28 + AppSpacing.md)
    }

    /// Edge-case rest copy when the user has zero entries in a
    /// given dimension (e.g. all records have a country but no
    /// city, so Cities leaderboard is empty even though the
    /// counter is non-zero). The tiles themselves stay enabled
    /// — the message lives inside the expanded leaderboard so
    /// the user gets feedback after tapping.
    private func emptyLeaderboard(messageKey: LocalizedStringKey) -> some View {
        Text(messageKey)
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.lg)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .clipShape(AppShape.lg)
    }

    // MARK: - Coverage row (Countries lens only)

    private var coverageRow: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "globe")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)

            Text("geoMap.stats.coverage \(stats.uniqueCountries) \(GeoConstants.totalCountries)")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(stats.uniqueCountries)))

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.sm)
    }
}

// MARK: - ToggleTile

/// Pressable variant of the C64-baseline `MetricTile`. Two visual
/// states:
///
/// - **Inactive** — `surfaceRaised` background, subtle border,
///   brand-coloured icon. Reads as a static info card.
/// - **Active** — `brandPrimary.opacity(0.12)` background, brand
///   stroke at 1.5 px, brand-coloured icon. Reads as "this lens
///   is currently expanded below."
///
/// The transition between states is animated by the parent's
/// `withAnimation(.snappy)` wrapping the `activeMetric` mutation,
/// so the background / border colour change rides the same
/// timing as the leaderboard slide-down — single coherent beat.
private struct ToggleTile: View {

    let symbolName: String
    let value: Int
    let label: LocalizedStringKey
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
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
                    .contentTransition(.numericText(value: Double(value)))

                Text(label)
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.vertical, AppSpacing.lg)
            .padding(.horizontal, AppSpacing.sm)
            .frame(maxWidth: .infinity)
            .background(
                AppShape.lg.fill(
                    isActive
                        ? Color.app.brandPrimary.opacity(0.12)
                        : Color.app.surfaceRaised
                )
            )
            .overlay(
                AppShape.lg.stroke(
                    isActive
                        ? Color.app.brandPrimary
                        : Color.app.borderSubtle,
                    lineWidth: isActive ? 1.5 : 0.5
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Rank badge

/// 🥇 🥈 🥉 for ranks 0 / 1 / 2 (top-3), greyed numeric label
/// (`4.` / `5.`) for the tail. Constant 28-pt frame keeps city /
/// country names left-aligned on the same vertical column across
/// all five rows.
private struct RankBadge: View {
    let rank: Int

    var body: some View {
        Group {
            switch rank {
            case 0: Text(verbatim: "🥇").font(.system(size: 20))
            case 1: Text(verbatim: "🥈").font(.system(size: 20))
            case 2: Text(verbatim: "🥉").font(.system(size: 20))
            default:
                Text(verbatim: "\(rank + 1).")
                    .font(.app.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
        .frame(width: 28, alignment: .center)
        .accessibilityHidden(true)
    }
}

// MARK: - TopCityRow

/// Read-only row in the Cities leaderboard. Layout:
/// `[medal/rank] [flag/glyph] [city name] [Spacer] [cups]`.
private struct TopCityRow: View {

    let rank: Int
    let entry: GeoMapTopLists.TopCityEntry

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            RankBadge(rank: rank)

            Group {
                if let code = entry.countryCode, let flag = countryFlag(for: code) {
                    Text(flag).font(.system(size: 22))
                } else {
                    // Same `building.2` glyph as the tile icon —
                    // keeps the city dimension visually consistent
                    // when a country code isn't available to surface
                    // a flag.
                    Image(systemName: "building.2")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.app.textTertiary)
                        .frame(width: 22)
                }
            }
            .accessibilityHidden(true)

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
}

// MARK: - TopCountryRow

/// Read-only row in the Countries leaderboard. Same shape as
/// `TopCityRow` but resolves a localised country name via
/// Foundation. The `Button`-wrapper drill-down was removed in
/// C64 polish v1 — this is pure-info now.
private struct TopCountryRow: View {

    let rank: Int
    let entry: GeoMapTopLists.TopCountryEntry
    let locale: Locale

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            RankBadge(rank: rank)

            Group {
                if let flag = countryFlag(for: entry.iso) {
                    Text(flag).font(.system(size: 22))
                } else {
                    Image(systemName: "globe")
                        .font(.system(size: 16, weight: .medium))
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
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text("geoMap.stats.row.country.a11y \(displayName) \(entry.cups)")
        )
    }

    /// Localised country name via Foundation (`"Italy"` in `en`,
    /// `"Италия"` in `ru`). Falls back to the raw ISO code when
    /// Foundation can't resolve it — rare, mostly our
    /// `ISOOverridesCatalog` non-standard codes (Kosovo "XK").
    private var displayName: String {
        locale.localizedString(forRegionCode: entry.iso) ?? entry.iso
    }
}

// MARK: - Flag emoji helper

/// Two-letter ASCII ISO → 🇮🇹-style flag. Same regional-indicator
/// math `CountryDetailSheet` and `ChartsFilterChipsRow` use;
/// duplicated here for module locality (third call site triggers
/// promotion to `Shared/`, per the project's DRY rule).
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
