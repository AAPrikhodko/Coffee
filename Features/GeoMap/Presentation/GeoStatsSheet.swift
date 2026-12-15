import SwiftUI

/// Unified GeoStats sheet (C64 + polish v1 + polish v2 + polish v3).
///
/// C64 polish v3 — what changed and why
/// ------------------------------------
///
/// Polish v2 shipped a "your coffee passport" caption + 3 hero
/// stat-lines (countries, cities, cups). Manual smoke surfaced
/// three issues the user wanted fixed:
///
/// 1. **Hero block was over-engineered.** The 3-line stack
///    competed with the toggle tiles for the same numbers
///    (cities + countries appeared *twice* on the same screen).
///    The user wanted a return to the v1 narrative phrase but
///    refined: one short sentence at the very top focused on
///    cups (the number cities/countries don't surface), with
///    the tile row owning cities and countries. **Cups lives in
///    the phrase, cities/countries live on the tiles** — every
///    number has exactly one home in the sheet.
/// 2. **Coverage line ("X of 195 countries") added clutter.**
///    Removed entirely — the Countries tile already shows the
///    number, and the "of 195" denominator turned out to be
///    less interesting than the leaderboard rows themselves.
/// 3. **Sheet height jumped between detents.** Polish v2 had
///    four `.height(N)` detents (default / cities-active /
///    countries-active / empty), and the system animated the
///    height swap on every toggle. The user wanted **one fixed
///    height** sized to fit a fully-expanded leaderboard, so
///    the sheet doesn't visually grow when a tile is tapped.
///    Polish v3 lands on a single `.height(660)` detent for
///    populated states (empty state still gets its own smaller
///    detent — it's a different content surface entirely).
///
/// Layout shape (polish v3)
/// ------------------------
///
/// ```
/// ╔════════════════════════════════════════╗
/// ║  Sheet title (nav-bar)            Done ║
/// ╠════════════════════════════════════════╣
/// ║                                        ║
/// ║   "You've drunk N cups of coffee ☕"   ║   ← always at top
/// ║                                        ║
/// ║  ┌──────────┐   ┌──────────┐           ║
/// ║  │ 🏙       │   │ 🌐        │          ║   ← tiles row
/// ║  │   N      │   │   N      │           ║
/// ║  │ Cities   │   │ Countries│           ║
/// ║  └──────────┘   └──────────┘           ║
/// ║                                        ║
/// ║  ┌────────────────────────────────────┐║
/// ║  │ 🥇 Москва                  3 cups  │║   ← active leaderboard
/// ║  │ 🥈 Париж                   2 cups  │║      (or hint, when none)
/// ║  │ ...                                │║
/// ║  └────────────────────────────────────┘║
/// ║                                        ║
/// ╚════════════════════════════════════════╝
/// ```
///
/// When **no tile is active** the leaderboard slot is replaced
/// by a vertically-centred hint copy ("Tap a metric to see top
/// stats") so the empty space below the tiles doesn't feel like
/// a layout bug. Same fixed height in both states — the only
/// thing that changes is what fills the lower half.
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

    // MARK: - Sheet height (polish v3.1 — TUNABLE constants)
    //
    // Single fixed populated height + smaller empty-state height.
    // No detent swap on tile toggle — that's intentional; the
    // sheet stays the same size whether you've activated a
    // leaderboard or not, only the content inside the bottom
    // slot swaps (hint copy ↔ leaderboard).
    //
    // ⚙️ Tune here if the sheet feels too tall / too short:
    //
    //   - `populatedHeight` — sized to fit a fully-expanded
    //     5-row leaderboard with the bottom-row corner radius
    //     fully visible at default Dynamic Type.
    //     Reasonable range: 560…700 pt.
    //
    //   - `emptyHeight` — comfortable card height when there
    //     are no records yet, without crowding the screen.
    //     Reasonable range: 300…380 pt.
    //
    // For reference, an iPhone 16 Pro is 852 pt tall; 600 pt ≈
    // 70% of screen. The user explicitly asked for "поменьше"
    // in polish v3.1, so the populated height was reduced from
    // 680 → 600.
    private static let populatedHeight: CGFloat = 600   // ⚙️ TUNABLE
    private static let emptyHeight: CGFloat = 340       // ⚙️ TUNABLE

    private var sheetHeight: CGFloat {
        stats.totalCups == 0 ? Self.emptyHeight : Self.populatedHeight
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.app.sheetBackground)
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

    // MARK: - Content router

    @ViewBuilder
    private var content: some View {
        if stats.totalCups == 0 {
            emptyStateCard
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
        } else {
            populatedContent
        }
    }

    // MARK: - Populated state (polish v3)

    /// Three vertical regions:
    /// - Hero phrase (top, fixed height).
    /// - Tiles row (under the phrase, fixed height).
    /// - Bottom slot — either active leaderboard (top-aligned,
    ///   fills remaining space) or centred hint copy.
    ///
    /// `Spacer(minLength: 0)` after the leaderboard's inner
    /// content keeps the card top-anchored so a 3-row leaderboard
    /// doesn't drift to the centre; the hint state, in contrast,
    /// uses `Spacer()` on both sides so the copy sits visually
    /// between tiles and the bottom edge.
    private var populatedContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            heroPhrase
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)

            tilesRow
                .padding(.horizontal, AppSpacing.lg)

            bottomSlot
                .padding(.horizontal, AppSpacing.lg)
                .padding(.bottom, AppSpacing.lg)
                .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Hero phrase (polish v3)

    /// The single narrative sentence at the top of the sheet:
    /// "You've drunk **N cups** of coffee ☕". Cups is the only
    /// number rendered here (cities + countries get their own
    /// tile slots below) so the phrase reads naturally without
    /// duplicating data.
    ///
    /// Why **not** an inline `OdometerNumber`
    /// --------------------------------------
    ///
    /// Wrapping the cups digit in an `OdometerNumber` would
    /// require splitting the localised string into "prefix"
    /// + "suffix" parts, which destroys plural-correct grammar
    /// (Russian needs three forms — `чашку` / `чашки` / `чашек`
    /// — selected by the count). One pluralised key with
    /// `monospacedDigit() + .contentTransition(.numericText())`
    /// gets us a clean numeric crossfade on update without the
    /// grammar split. The slot-machine roll is reserved for the
    /// tile cells where the number stands alone and per-digit
    /// rolling reads cleanly.
    private var heroPhrase: some View {
        Text("geoMap.stats.hero.phrase.cups \(stats.totalCups)")
            .font(.app.title3.weight(.semibold))
            .foregroundStyle(Color.app.textPrimary)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .contentTransition(.numericText(value: Double(stats.totalCups)))
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityAddTraits(.isHeader)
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

    // MARK: - Bottom slot (hint or leaderboard)

    /// Fills the space between tiles and the bottom edge. When
    /// no tile is active we centre a one-line hint vertically
    /// (Spacer-Spacer sandwich). When a tile is active we render
    /// the leaderboard top-aligned with a trailing `Spacer` so a
    /// 2-row leaderboard doesn't centre awkwardly.
    @ViewBuilder
    private var bottomSlot: some View {
        if let active = activeMetric {
            VStack(spacing: 0) {
                topList(for: active)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top)
                                .combined(with: .opacity),
                            removal: .opacity
                        )
                    )
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack {
                Spacer(minLength: 0)
                hintCopy
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var hintCopy: some View {
        Text("geoMap.stats.hint.tapToSeeTop")
            .font(.app.subheadline)
            .foregroundStyle(Color.app.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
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

    // MARK: - Empty state (polish v3 — adapted copy)

    /// Shown when the user has zero records. Polish v3 drops the
    /// "Your coffee passport" hero terminology (which only
    /// landed in v2 and the user retired in this v3 design),
    /// goes with a friendly globe icon + a single-paragraph
    /// invitation explaining what the surface will populate
    /// with. No call-to-action button — AddRecord is one tap
    /// away on the tab bar, and a duplicate CTA here would
    /// duplicate the global one.
    private var emptyStateCard: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "globe.europe.africa.fill")
                .font(.system(size: 48, weight: .regular))
                .foregroundStyle(Color.app.brandPrimary.opacity(0.5))
                .padding(.top, AppSpacing.lg)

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

/// Read-only row in the Cities leaderboard. Cup count reads
/// "12 cups" / "12 чашек" (plural-aware) at `subheadline.regular`
/// — Charts uses `subheadline.semibold` for the analogous slot,
/// we go a step lighter so the city name reads as the primary
/// information and the count plays second.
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
