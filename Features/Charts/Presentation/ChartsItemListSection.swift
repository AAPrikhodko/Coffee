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
    let resolver: ChartsFilterDisplayResolver
    let onApplyFilter: (ChartsFilter) -> Void
    let locale: Locale

    init(
        items: [ChartsGroupItem],
        measure: ChartsMeasure,
        baseCurrencyCode: String,
        groupBy: ChartsGroupBy,
        resolver: ChartsFilterDisplayResolver,
        onApplyFilter: @escaping (ChartsFilter) -> Void,
        locale: Locale = .current
    ) {
        self.items = items
        self.measure = measure
        self.baseCurrencyCode = baseCurrencyCode
        self.groupBy = groupBy
        self.resolver = resolver
        self.onApplyFilter = onApplyFilter
        self.locale = locale
    }

    var body: some View {
        if items.isEmpty {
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

        Button {
            guard !isUnknown, let filterValue = item.filterValue else { return }
            let filter = ChartsFilter(kind: filterKind, value: filterValue)
            onApplyFilter(filter)
        } label: {
            HStack(spacing: AppSpacing.md) {
                Circle()
                    .fill(ChartsItemPalette.color(forIndex: colorIndex))
                    .frame(width: 12, height: 12)
                Text(title)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: AppSpacing.sm)
                valueColumn(display: valueDisplay, percent: percent)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isUnknown)
        .opacity(isUnknown ? 0.55 : 1.0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text("charts.list.row.accessibility \(title) \(valueDisplay.valueAccessibility) \(percent)")
        )
        .accessibilityHint(
            isUnknown
                ? Text(LocalizedStringKey(""))
                : Text("charts.list.row.tap.hint")
        )
    }

    @ViewBuilder
    private func valueColumn(
        display: ChartsTotalDisplay.Output,
        percent: Int
    ) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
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
            Text("\(percent)%")
                .font(.app.caption1)
                .foregroundStyle(Color.app.textTertiary)
                .monospacedDigit()
        }
    }

    // MARK: - Empty state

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
