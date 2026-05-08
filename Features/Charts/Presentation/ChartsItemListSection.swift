import SwiftUI

/// Drill-down list rendered under the donut/bar chart.
///
/// One row per `ChartsGroupItem`, sorted as the items arrive (the
/// view-model already orders by descending value via
/// `ChartsStats.compute`). Layout mirrors Apple Health's
/// "Sources" / "Categories" rows:
///
/// ```
/// [● color]  Espresso                     800 RUB    42 %
/// [● color]  Cappuccino                   500 RUB    26 %
/// [● tint ]  Other                        100 RUB     5 %    ← unknown bucket, disabled
/// ```
///
/// Tapping a tappable row turns the item into a `ChartsFilter` and
/// hands it up via `onApplyFilter`. The view-model drops the
/// matching `groupBy` option and advances to the next available one
/// in `applyFilter(_:)`. The "Unknown" row (`filterValue == nil`)
/// can't be filtered on — there's no stable id to attach — so it's
/// rendered at reduced opacity and `.disabled(true)`.
///
/// Visual coupling with the donut
/// ------------------------------
///
/// The colour dot uses the same `ChartsItemPalette.color(forIndex:)`
/// as the donut sector at the matching index, so a tap on the donut
/// and a tap on the row visually point at the same group.
struct ChartsItemListSection: View {

    let items: [ChartsGroupItem]
    let measure: ChartsMeasure
    let baseCurrencyCode: String
    let groupBy: ChartsGroupBy
    let activeFilters: [ChartsFilter]
    /// True when no other group-by axis is available given current
    /// filters — i.e. the drill-down chain is at its terminal node.
    /// We swap the list for an "open records" CTA in that state
    /// (L1B): there's nothing left to *break down*, only records
    /// to *look at*.
    let isChainExhausted: Bool
    let resolver: ChartsFilterDisplayResolver
    /// **D11 (polish v2.2):** when a donut sector is selected, the
    /// matching row gets a soft tint + leading accent strip so the
    /// chart and list highlight in lock-step. Read-only here —
    /// the list never *initiates* selection, only mirrors it.
    let selectedItemID: String?
    let onApplyFilter: (ChartsFilter) -> Void
    let onClearFilters: () -> Void
    /// Tap handler for the terminal CTA. Wired in C49 to a
    /// `RecordsSheet` presentation; passed as `nil` until then so
    /// the button is hidden cleanly without a dead tap target.
    let onViewAllRecords: (() -> Void)?
    let locale: Locale

    init(
        items: [ChartsGroupItem],
        measure: ChartsMeasure,
        baseCurrencyCode: String,
        groupBy: ChartsGroupBy,
        activeFilters: [ChartsFilter],
        isChainExhausted: Bool,
        resolver: ChartsFilterDisplayResolver,
        selectedItemID: String? = nil,
        onApplyFilter: @escaping (ChartsFilter) -> Void,
        onClearFilters: @escaping () -> Void,
        onViewAllRecords: (() -> Void)? = nil,
        locale: Locale = .current
    ) {
        self.items = items
        self.measure = measure
        self.baseCurrencyCode = baseCurrencyCode
        self.groupBy = groupBy
        self.activeFilters = activeFilters
        self.isChainExhausted = isChainExhausted
        self.resolver = resolver
        self.selectedItemID = selectedItemID
        self.onApplyFilter = onApplyFilter
        self.onClearFilters = onClearFilters
        self.onViewAllRecords = onViewAllRecords
        self.locale = locale
    }

    /// Resolution rule for which body to render. Order matters —
    /// "filters yielded zero records" beats "chain exhausted" so
    /// the user always gets actionable copy ("remove a filter")
    /// instead of a dead-end "view records" prompt for an empty
    /// dataset.
    var body: some View {
        if items.isEmpty, !activeFilters.isEmpty {
            filterEmptyState
        } else if isChainExhausted {
            terminalCTA
        } else if items.isEmpty {
            emptyState
        } else {
            listCard
        }
    }

    // MARK: - Card

    private var listCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item: item, colorIndex: index)
                if index != items.count - 1 {
                    Divider()
                        .padding(.leading, listDividerInset)
                }
            }
        }
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        // v2.5: clip the (background + rows) composite to the same
        // rounded rect so the selected-row tint and 3pt accent
        // strip follow the card's corners on the first and last
        // rows. Without this, square-cornered rectangles inside
        // the row backgrounds bled past the rounded card edge.
        // Stroke is added *after* the clip so it remains a clean
        // 0.5pt outline regardless.
        .clipShape(AppShape.lg)
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .padding(.horizontal, AppSpacing.lg)
    }

    private var listDividerInset: CGFloat {
        // Aligned with the start of the title text:
        // horizontal padding (md) + dot (12pt) + spacing (md)
        AppSpacing.md + 12 + AppSpacing.md
    }

    // MARK: - Row

    @ViewBuilder
    private func row(item: ChartsGroupItem, colorIndex: Int) -> some View {
        let title = displayTitle(for: item)
        let valueDisplay = ChartsTotalDisplay.formatValue(
            item.value,
            measure: measure,
            currencyCode: baseCurrencyCode,
            locale: locale
        )
        let percent = Int(item.percent.rounded())
        let isUnknown = item.filterValue == nil
        // Row noun for `.cups` measure (D9) — domain stores cups
        // counts as `Decimal` (1 per record) so we coerce here for
        // the plural format key. Other measures pass `nil` and
        // fall through to the generic numeric column.
        let cupsCount: Int? = measure == .cups
            ? Int(truncating: NSDecimalNumber(decimal: item.value))
            : nil

        let isSelected = selectedItemID != nil && item.id == selectedItemID
        let accentColor = ChartsItemPalette.color(forIndex: colorIndex)

        Button {
            guard !isUnknown, let filterValue = item.filterValue else { return }
            let filter = ChartsFilter(kind: filterKind, value: filterValue)
            onApplyFilter(filter)
        } label: {
            HStack(spacing: AppSpacing.md) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 12, height: 12)
                Text(title)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: AppSpacing.sm)
                valueColumn(display: valueDisplay, percent: percent, cupsCount: cupsCount)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .frame(minHeight: 44)
            // Selected state — soft brand-tinted background +
            // 3pt leading accent strip in the same palette colour
            // as the donut sector. Mirrors Apple Activity rings
            // detail rows when a workout is highlighted.
            .background(alignment: .leading) {
                if isSelected {
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(accentColor)
                            .frame(width: 3)
                        Rectangle()
                            .fill(accentColor.opacity(0.10))
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isUnknown)
        .opacity(isUnknown ? 0.55 : 1.0)
        .animation(.snappy(duration: 0.18), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text("charts.list.row.accessibility \(title) \(valueDisplay.valueAccessibility) \(percent)")
        )
        .accessibilityHint(
            isUnknown
                ? Text(LocalizedStringKey(""))
                : Text("charts.list.row.tap.hint")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Right-aligned column with the row's measure value + percent.
    ///
    /// **D9 (polish v2.2):** for `.cups`, the row renders the
    /// plural-aware noun next to the count ("12 чашек" / "12
    /// cups") instead of a bare number — gives the row its own
    /// unit context independent of the hero's measure label.
    /// `.spent` keeps its full money string; `.liters` keeps its
    /// localised "L"/"Л" suffix.
    ///
    /// **D10 (polish v2.2):** percent drops one font step
    /// (`caption1` → `caption2`) so the value dominates the eye
    /// scan. Tertiary colour stays.
    @ViewBuilder
    private func valueColumn(
        display: ChartsTotalDisplay.Output,
        percent: Int,
        cupsCount: Int?
    ) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            if let cupsCount {
                Text("charts.list.row.cups \(cupsCount)")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .monospacedDigit()
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(display.value)
                        .font(.app.subheadline.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .monospacedDigit()
                    if let suffix = display.unitSuffix {
                        Text(suffix)
                            .font(.app.caption1)
                            .foregroundStyle(Color.app.textSecondary)
                    }
                }
            }
            Text("\(percent)%")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textTertiary)
                .monospacedDigit()
        }
    }

    // MARK: - Empty state — generic (no records, no filters)

    private var emptyState: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 28))
                .foregroundStyle(Color.app.textTertiary)
            Text("charts.list.empty.title")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
            Text("charts.list.empty.description")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xl)
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Empty state — L3 (filters present, zero matches)

    /// Renders when the active filters yield zero records in the
    /// current period. The chip strip at the top already gives
    /// granular per-filter removal, so we only add a single
    /// "Clear all" CTA here — covers the "I made a mistake, undo
    /// everything" path with one tap.
    private var filterEmptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 30))
                .foregroundStyle(Color.app.textTertiary)
            VStack(spacing: AppSpacing.xs) {
                Text("charts.list.empty.filtered.title")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .multilineTextAlignment(.center)
                Text("charts.list.empty.filtered.description")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .multilineTextAlignment(.center)
            }
            AppButton(
                "charts.list.empty.filtered.clearAll",
                variant: .secondary,
                size: .small,
                leadingIcon: .close,
                action: onClearFilters
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xl)
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Terminal CTA — L1B (chain exhausted)

    /// Soft, action-oriented copy for "you've drilled as far as
    /// the dataset allows; here are the actual records". The
    /// button is the only meaningful action available at this
    /// node — see Apple Health's Sources detail when only one
    /// source remains.
    private var terminalCTA: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 30))
                .foregroundStyle(Color.app.textTertiary)
            Text("charts.list.terminal.title")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
            if let onViewAllRecords {
                AppButton(
                    "charts.list.terminal.cta",
                    variant: .secondary,
                    size: .small,
                    leadingIcon: .list,
                    action: onViewAllRecords
                )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xl)
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Helpers

    private var filterKind: ChartsFilter.Kind {
        switch groupBy {
        case .drinkType: return .drinkType
        case .country:   return .country
        case .city:      return .city
        }
    }

    private func displayTitle(for item: ChartsGroupItem) -> String {
        guard let filterValue = item.filterValue else {
            return String(localized: "charts.donut.selected.unknown")
        }
        let filter = ChartsFilter(kind: filterKind, value: filterValue)
        return resolver.display(filter).title
    }
}
