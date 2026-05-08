import SwiftUI

/// Segmented control for picking between the donut and bar
/// visualisation under the chart hero (C47).
///
/// Pairs with `ChartsMeasureSwitcher` in the same row above the
/// hero card — measure (Spent / Cups / Liters) on the left, chart
/// type (Pie / Bar) on the right. Both are `iconOnly`, both use
/// Apple's native `.segmented` Picker for selection animation,
/// haptic, accessibility traits, and dynamic-type behaviour.
///
/// Iconography matches the `coffee.md` spec: `chart.pie` for the
/// donut option and `chart.bar` for the bar option — universal
/// SF Symbols that read the same across locales.
struct ChartsChartTypeSwitcher: View {
    @Binding var chartType: ChartsChartType
    /// Optional callback fired when the user picks a new chart
    /// type. The view-model setter (`setChartType`) does the
    /// persistence; the binding stays the source of truth so
    /// SwiftUI animates the segment swap naturally.
    let onChange: (ChartsChartType) -> Void

    init(
        chartType: Binding<ChartsChartType>,
        onChange: @escaping (ChartsChartType) -> Void = { _ in }
    ) {
        self._chartType = chartType
        self.onChange = onChange
    }

    var body: some View {
        Picker("charts.chartType.picker", selection: $chartType) {
            ForEach(ChartsChartType.allCases, id: \.self) { type in
                Label(type.titleKey, systemImage: type.iconName)
                    .labelStyle(.iconOnly)
                    .tag(type)
            }
        }
        .pickerStyle(.segmented)
        .tint(Color.app.brandPrimary)
        .onChange(of: chartType) { _, newValue in
            onChange(newValue)
        }
    }
}

// MARK: - ChartsChartType UI metadata

extension ChartsChartType {
    /// Localised title used by the segmented picker for VoiceOver
    /// (the visible label is hidden via `.iconOnly`).
    var titleKey: LocalizedStringKey {
        switch self {
        case .donut: return "charts.chartType.donut"
        case .bar:   return "charts.chartType.bar"
        }
    }

    /// SF Symbol shown in the segmented picker. Matches the
    /// universal Apple iconography for these chart shapes.
    var iconName: String {
        switch self {
        case .donut: return "chart.pie"
        case .bar:   return "chart.bar"
        }
    }
}
