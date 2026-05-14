import SwiftUI

/// Unified GeoStats sheet (C64 + polish v1 + polish v2).
///
/// C64 polish v2 — what changed and why
/// ------------------------------------
///
/// Polish v1 shipped a hero **prose phrase** ("You've visited N
/// countries, M cities and drunk K cups of coffee!") with
/// `.contentTransition(.numericText())` applied to the whole
/// `Text`. Manual smoke surfaced two issues:
///
/// 1. The numericText transition cross-faded the **entire**
///    string (words + digits) on each value change. The user
///    wanted **slot-machine roll on digits only**.
/// 2. The single-line prose layout looked busy: words and
///    numbers in the same flat run, with mid-word line breaks
///    on smaller widths.
///
/// Polish v2 splits the hero into two layers:
///
/// - **Title sentence** ("Your coffee passport ☕") — small
///   uppercase tracked caption, sets the tone.
/// - **3 stat lines** below it: each row is `[icon] [big number]
///   [label]`. The number is rendered through `OdometerNumber`
///   — a custom slot-machine reel that rolls per-digit (units
///   independently of tens, etc.). Words and numbers no longer
///   share a `Text`, so the roll is clean.
///
/// Other v2 changes:
///
/// - **State-driven `.height(N)` detent.** The sheet auto-resizes
///   between four known states (empty, default, cities-active,
///   countries-active) so the entire active leaderboard is
///   visible without scroll. SwiftUI animates the height change
///   on detent swap — same beat as the leaderboard slide-down.
/// - **Empty-state card** replaces hero + tiles + hint when the
///   user has zero records. Friendly placeholder copy explains
///   what will appear once they log a coffee with a location.
/// - **Top-N rows now read "X cup/s"** (`subheadline.regular`,
///   plural-aware) instead of a bare number. Charts uses
///   `subheadline.semibold` for similar-looking rows; we go a
///   notch lighter to keep the leaderboard from competing with
///   the city / country name.
///
/// What stays from v1
/// ------------------
///
/// - 2 toggle tiles (Cities `building.2` / Countries `globe`) —
///   Cups never had its own honest top-N; its number lives in
///   the hero.
/// - Hint copy under tiles ("Tap a metric to see top stats").
/// - Medals 🥇🥈🥉 for top-3, faded "4." / "5." for the tail.
/// - Coverage line ("X of 195 countries") only when Countries
///   lens is active.
/// - No country drill-down — leaderboard rows are pure-info.
struct GeoStatsSheet: View {

    let stats: GeoMapStats
    let topLists: GeoMapTopLists
    let locale: Locale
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

    private enum ActiveMetric: Hashable {
        case cities
        case countries
    }

    @State private var activeMetric: ActiveMetric?

    // MARK: - Sheet height (state-driven detent, polish v2 / Q3)

    /// Hand-tuned heights chosen to fit content snugly without
    /// scrolling at default Dynamic Type. The state-driven detent
    /// swap is the cleanest way SwiftUI lets us auto-size a sheet
    /// — `[.height(N)]` rebinds and the system animates the
    /// height change in the same animation curve as our toggle.
    /// Future polish could measure content via `PreferenceKey`
    /// for fully Dynamic-Type-proof sizing, but the four
    /// hand-tuned values cover ~95% of the realistic range and
    /// keep the implementation simple.
    private var sheetHeight: CGFloat {
        if stats.totalCups == 0 { return 320 }
        switch activeMetric {
        case .none:       return 360
        case .cities:     return 620
        case .countries:  return 640
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if stats.totalCups == 0 {
                        emptyStateCard
                    } else {
                        heroBlock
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
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.lg)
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
        .presentationDetents([.height(sheetHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled)
    }

    // MARK: - Empty state (Q4)

    private var emptyStateCard: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "globe.europe.africa.fill")
                .font(.system(size: 48, weight: .regular))
                .foregroundStyle(Color.app.brandPrimary.opacity(0.5))
                .padding(.top, AppSpacing.lg)

            Text("geoMap.stats.empty.title")
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("geoMap.stats.empty.body")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.lg)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Hero block (polish v2 — Q1+Q2)

    /// Title sentence + 3 stat lines. Numbers are `OdometerNumber`
    /// instances so the digit roll is per-cell, not a flat
    /// cross-fade of the whole string.
    private var heroBlock: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("geoMap.stats.hero.title")
                .font(.app.caption1.weight(.semibold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(Color.app.textSecondary)

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                heroLine(
                    symbolName: "globe",
                    value: stats.uniqueCountries,
                    label: "geoMap.stats.tile.countries.label"
                )
                heroLine(
                    symbolName: "building.2",
                    value: stats.uniqueCities,
                    label: "geoMap.stats.tile.cities.label"
                )
                heroLine(
                    symbolName: "cup.and.saucer.fill",
                    value: stats.totalCups,
                    label: "geoMap.stats.hero.cups"
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One row of the hero block. Layout:
    /// `[24pt brand symbol] [OdometerNumber rounded title] [label]`.
    /// The label sits to the **right** of the number rather than
    /// under it because vertical real-estate in `.height(360)` is
    /// tight; reading direction L → R keeps the parse flow natural.
    private func heroLine(
        symbolName: String,
        value: Int,
        label: LocalizedStringKey
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 28, alignment: .center)

            OdometerNumber(
                value: value,
                font: .system(.title, design: .rounded),
                weight: .bold,
                foregroundStyle: Color.app.textPrimary
            )
            .frame(minWidth: 56, alignment: .leading)

            Text(label)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Tiles row (toggleable lenses)

    private var tilesRow: some View {
        HStack(spacing: AppSpacing.md) {
            ToggleTile(
                symbolName: "building.2",
                value: stats.uniqueCities,
                label: "geoMap.stats.tile.cities.label",
                isActive: activeMetric == .cities,
                action: { toggle(.cities) }
            )
            ToggleTile(
                symbolName: "globe",
                value: stats.uniqueCountries,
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

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.sm)
    }
}

// MARK: - ToggleTile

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

                OdometerNumber(
                    value: value,
                    font: .system(.title, design: .rounded),
                    weight: .bold,
                    foregroundStyle: Color.app.textPrimary
                )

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

/// Read-only row in the Cities leaderboard. Q5 polish: cup count
/// reads "12 cups" / "12 чашек" (plural-aware) at
/// `subheadline.regular` — Charts uses `subheadline.semibold` for
/// the analogous slot, we go a step lighter so the city name
/// reads as the primary information and the count plays second.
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

            Text("geoMap.stats.row.cups \(entry.cups)")
                .font(.app.subheadline)
                .monospacedDigit()
                .foregroundStyle(Color.app.textSecondary)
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

            Text("geoMap.stats.row.cups \(entry.cups)")
                .font(.app.subheadline)
                .monospacedDigit()
                .foregroundStyle(Color.app.textSecondary)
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

    private var displayName: String {
        locale.localizedString(forRegionCode: entry.iso) ?? entry.iso
    }
}

// MARK: - Flag emoji helper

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
