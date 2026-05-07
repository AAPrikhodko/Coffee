import SwiftUI

/// The chart card frame that hosts both the donut visualisation and
/// the centred hero info.
///
/// In **C45** the donut from `ChartsDonutChart` lays out as the
/// background of the card, and the hero text sits inside the donut
/// hole. The text shrinks (44 pt → 36 pt) when the donut is present
/// so it never overlaps the ring; when there's nothing to chart
/// (no records, or every record is unconverted), the donut is
/// suppressed and the hero text returns to its full size.
///
/// Sector selection
/// ----------------
///
/// Tapping a donut sector replaces the centre "Total" text with the
/// per-sector "value · label · share" trio. Tap-outside or another
/// sector swap. Selection is local UI state — clearing it when the
/// underlying items change keeps a stale id from out-living the
/// data it points to.
///
/// Edge-peek (8 pt strips on either side)
/// --------------------------------------
///
/// The kickoff chose **arrow-nav + edge-peek** for period navigation:
/// the user uses the chevrons on `ChartsPeriodNavHeader`, but the
/// chart card hints that adjacent periods exist via 8 pt strips of
/// muted colour clinging to the card on each side. When the boundary
/// is reached (no previous / no next period), the corresponding
/// strip fades out — a quiet visual cue that nav is at an end.
///
/// We deliberately **don't** render miniature versions of the
/// adjacent charts here. The full carousel pattern (real previews
/// of prev/next) is C47.
struct ChartsHeroCard: View {

    let stats: ChartsStats
    let previousStats: ChartsStats?
    let previousPeriodPresentation: ChartsPeriod.ChipPresentation?
    let resolver: ChartsFilterDisplayResolver
    let isLoading: Bool
    let canGoPrev: Bool
    let canGoNext: Bool
    let locale: Locale

    @State private var selectedItemID: String?

    init(
        stats: ChartsStats,
        previousStats: ChartsStats?,
        previousPeriodPresentation: ChartsPeriod.ChipPresentation?,
        resolver: ChartsFilterDisplayResolver,
        isLoading: Bool,
        canGoPrev: Bool,
        canGoNext: Bool,
        locale: Locale = .current
    ) {
        self.stats = stats
        self.previousStats = previousStats
        self.previousPeriodPresentation = previousPeriodPresentation
        self.resolver = resolver
        self.isLoading = isLoading
        self.canGoPrev = canGoPrev
        self.canGoNext = canGoNext
        self.locale = locale
    }

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            edgePeek(visible: canGoPrev)
            heroCard
            edgePeek(visible: canGoNext)
        }
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Hero card

    /// Donut shows iff there are items to draw and a non-zero total
    /// (otherwise SectorMark renders nothing and the empty centred
    /// hero is the right UX anyway).
    private var hasDonut: Bool {
        !stats.items.isEmpty && stats.totalValue > 0
    }

    private var selectedItem: ChartsGroupItem? {
        guard let selectedItemID else { return nil }
        return stats.items.first(where: { $0.id == selectedItemID })
    }

    private var heroCard: some View {
        ZStack {
            if isLoading {
                ProgressView()
                    .controlSize(.large)
            } else {
                if hasDonut {
                    ChartsDonutChart(
                        items: stats.items,
                        selectedItemID: selectedItemID,
                        onSelectionChange: { selectedItemID = $0 }
                    )
                    .padding(AppSpacing.xs)
                }
                heroInfo
                    .frame(maxWidth: hasDonut ? 180 : .infinity)
            }
        }
        .frame(height: 240)
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.lg)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .appShadow(.soft)
        .onChange(of: stats.items.map(\.id)) { _, newIDs in
            // Drop the selection when its id no longer exists in
            // the new items list — happens when period / measure /
            // filters change.
            if let id = selectedItemID, !newIDs.contains(id) {
                selectedItemID = nil
            }
        }
    }

    @ViewBuilder
    private var heroInfo: some View {
        if let item = selectedItem {
            selectedSectorInfo(item: item)
        } else {
            totalInfo
        }
    }

    // MARK: - Total (no selection)

    private var totalInfo: some View {
        let display = ChartsTotalDisplay.format(stats: stats, locale: locale)
        return VStack(spacing: AppSpacing.xs) {
            valueRow(value: display.value, suffix: display.unitSuffix, accessibility: display.valueAccessibility)

            Text(stats.measure.heroSubtitleKey)
                .font(hasDonut ? .app.footnote : .app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.9)

            deltaLine

            recordCountLine
        }
    }

    @ViewBuilder
    private var deltaLine: some View {
        if let delta = ChartsDelta.compute(
            current: stats.totalValue,
            previous: previousStats?.totalValue
        ),
           let previousPeriodPresentation {
            let percent = Int(delta.percent.rounded())
            HStack(spacing: AppSpacing.xxs) {
                Image(systemName: delta.direction == .up ? "arrow.up.right" : "arrow.down.right")
                    .font(.app.caption1.weight(.semibold))
                    .foregroundStyle(delta.direction == .up ? Color.app.success : Color.app.error)
                Text("\(percent)%")
                    .font(.app.caption1.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(delta.direction == .up ? Color.app.success : Color.app.error)
                Text("charts.delta.context \(previousPeriodLabel(presentation: previousPeriodPresentation))")
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textTertiary)
            }
            .lineLimit(1)
            .padding(.top, AppSpacing.xxs)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                Text(delta.direction == .up
                     ? "charts.delta.up.accessibility \(percent)"
                     : "charts.delta.down.accessibility \(percent)")
            )
        }
    }

    @ViewBuilder
    private var recordCountLine: some View {
        if stats.recordsInPeriod == 0 {
            Text("charts.records.none")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .padding(.top, AppSpacing.xs)
        } else {
            HStack(spacing: AppSpacing.sm) {
                Text("charts.records.count \(stats.recordsInPeriod)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                if stats.unconvertedRecordsCount > 0 {
                    Text("charts.records.unconverted \(stats.unconvertedRecordsCount)")
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.warning)
                }
            }
            .padding(.top, AppSpacing.xxs)
        }
    }

    // MARK: - Selected sector

    private func selectedSectorInfo(item: ChartsGroupItem) -> some View {
        let valueDisplay = ChartsTotalDisplay.formatValue(
            item.value,
            measure: stats.measure,
            currencyCode: stats.baseCurrencyCode,
            locale: locale
        )
        let title = displayTitle(for: item)
        let percent = Int(item.percent.rounded())

        return VStack(spacing: AppSpacing.xs) {
            valueRow(
                value: valueDisplay.value,
                suffix: valueDisplay.unitSuffix,
                accessibility: valueDisplay.valueAccessibility
            )

            Text("charts.donut.selected.subtitle \(title) \(percent)")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.top, AppSpacing.xxs)
        }
    }

    /// Resolves an item to its display title using the filter
    /// resolver. Items without a filter value (the synthetic
    /// "Unknown" bucket) show a localised "Other" label.
    private func displayTitle(for item: ChartsGroupItem) -> String {
        guard let filterValue = item.filterValue else {
            return String(localized: "charts.donut.selected.unknown")
        }
        let kind: ChartsFilter.Kind
        switch stats.groupBy {
        case .drinkType: kind = .drinkType
        case .country: kind = .country
        case .city: kind = .city
        }
        let filter = ChartsFilter(kind: kind, value: filterValue)
        return resolver.display(filter).title
    }

    private func previousPeriodLabel(presentation: ChartsPeriod.ChipPresentation) -> String {
        switch presentation {
        case .literal(let value):
            return value
        case .localizedKey(let key):
            return String(localized: String.LocalizationValue(key))
        }
    }

    // MARK: - Shared bits

    @ViewBuilder
    private func valueRow(value: String, suffix: String?, accessibility: String) -> some View {
        let bigSize: CGFloat = hasDonut ? 36 : 44
        let suffixFont: Font = hasDonut ? .app.subheadline : .app.title3

        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Text(value)
                .font(.system(size: bigSize, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let suffix {
                Text(suffix)
                    .font(suffixFont)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(accessibility))
    }

    // MARK: - Edge-peek

    private func edgePeek(visible: Bool) -> some View {
        AppShape.sm
            .fill(Color.app.backgroundSecondary)
            .frame(width: 8, height: 240)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(true)
    }
}

// MARK: - ChartsMeasure UI metadata

extension ChartsMeasure {
    /// Subtitle shown under the big number ("Spent in this period",
    /// "Cups recorded", "Litres consumed"). Localised; the period
    /// chip carries the actual time-frame label.
    var heroSubtitleKey: LocalizedStringKey {
        switch self {
        case .spent:  return "charts.hero.subtitle.spent"
        case .cups:   return "charts.hero.subtitle.cups"
        case .liters: return "charts.hero.subtitle.liters"
        }
    }
}
